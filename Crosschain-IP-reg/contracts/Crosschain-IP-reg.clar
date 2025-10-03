;; Cross-Chain IP Rights Registry Smart Contract
;; A decentralized registry for managing intellectual property rights across chains

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-transfer (err u104))
(define-constant err-disputed (err u105))
(define-constant err-expired (err u106))

;; Data Variables
(define-data-var next-ip-id uint u1)
(define-data-var registry-fee uint u1000000) ;; 1 STX in microSTX

;; IP Rights Structure
(define-map ip-rights
    uint ;; IP ID
    {
        creator: principal,
        current-owner: principal,
        ip-hash: (buff 32),
        title: (string-ascii 256),
        category: (string-ascii 64),
        registration-time: uint,
        expiration-time: uint,
        status: (string-ascii 20),
        cross-chain-ref: (optional (string-ascii 128)),
        royalty-percentage: uint
    }
)

;; Ownership History
(define-map ownership-history
    {ip-id: uint, transfer-id: uint}
    {
        from: principal,
        to: principal,
        transfer-time: uint,
        transfer-price: uint
    }
)

;; Transfer Tracking
(define-map transfer-count uint uint)

;; License Agreements
(define-map licenses
    {ip-id: uint, licensee: principal}
    {
        granted-by: principal,
        start-time: uint,
        end-time: uint,
        license-type: (string-ascii 64),
        fee-paid: uint,
        active: bool
    }
)

;; Dispute Management
(define-map disputes
    {ip-id: uint, dispute-id: uint}
    {
        filed-by: principal,
        filed-against: principal,
        filed-time: uint,
        reason: (string-ascii 512),
        status: (string-ascii 20),
        resolved-time: (optional uint)
    }
)

(define-map dispute-count uint uint)

;; Cross-Chain Verification
(define-map chain-verifications
    {chain-id: (string-ascii 64), ip-id: uint}
    {
        verified: bool,
        verification-time: uint,
        verifier: principal,
        chain-address: (string-ascii 128)
    }
)

;; Royalty Tracking
(define-map royalty-payments
    {ip-id: uint, payment-id: uint}
    {
        payer: principal,
        amount: uint,
        payment-time: uint,
        purpose: (string-ascii 128)
    }
)

(define-map royalty-payment-count uint uint)

;; Read-only functions

(define-read-only (get-ip-rights (ip-id uint))
    (map-get? ip-rights ip-id)
)

(define-read-only (get-ownership-history (ip-id uint) (transfer-id uint))
    (map-get? ownership-history {ip-id: ip-id, transfer-id: transfer-id})
)

(define-read-only (get-license (ip-id uint) (licensee principal))
    (map-get? licenses {ip-id: ip-id, licensee: licensee})
)

(define-read-only (get-dispute (ip-id uint) (dispute-id uint))
    (map-get? disputes {ip-id: ip-id, dispute-id: dispute-id})
)

(define-read-only (get-chain-verification (ip-id uint) (chain-identifier (string-ascii 64)))
    (map-get? chain-verifications {chain-id: chain-identifier, ip-id: ip-id})
)

(define-read-only (get-transfer-count (ip-id uint))
    (default-to u0 (map-get? transfer-count ip-id))
)

(define-read-only (get-dispute-count (ip-id uint))
    (default-to u0 (map-get? dispute-count ip-id))
)

(define-read-only (get-registry-fee)
    (ok (var-get registry-fee))
)

(define-read-only (get-next-ip-id)
    (ok (var-get next-ip-id))
)

;; Public functions

;; Register new IP rights
(define-public (register-ip-rights 
    (ip-hash (buff 32))
    (title (string-ascii 256))
    (category (string-ascii 64))
    (duration-days uint)
    (cross-chain-ref (optional (string-ascii 128)))
    (royalty-percentage uint))
    (let
        (
            (ip-id (var-get next-ip-id))
            (current-time (unwrap! (get-time) (err u999)))
            (expiration-time (+ current-time (* duration-days u86400)))
        )
        ;; Validate royalty percentage (0-100)
        (asserts! (<= royalty-percentage u100) (err u107))
        
        ;; Pay registration fee
        (try! (stx-transfer? (var-get registry-fee) tx-sender contract-owner))
        
        ;; Create IP rights entry
        (map-set ip-rights ip-id
            {
                creator: tx-sender,
                current-owner: tx-sender,
                ip-hash: ip-hash,
                title: title,
                category: category,
                registration-time: current-time,
                expiration-time: expiration-time,
                status: "active",
                cross-chain-ref: cross-chain-ref,
                royalty-percentage: royalty-percentage
            }
        )
        
        ;; Initialize transfer count
        (map-set transfer-count ip-id u0)
        (map-set dispute-count ip-id u0)
        (map-set royalty-payment-count ip-id u0)
        
        ;; Increment next ID
        (var-set next-ip-id (+ ip-id u1))
        
        (ok ip-id)
    )
)

;; Transfer IP ownership
(define-public (transfer-ip-rights (ip-id uint) (new-owner principal) (price uint))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (current-time (unwrap! (get-time) (err u999)))
            (transfer-id (get-transfer-count ip-id))
        )
        ;; Verify ownership
        (asserts! (is-eq tx-sender (get current-owner ip-data)) err-unauthorized)
        
        ;; Verify not disputed
        (asserts! (is-eq (get status ip-data) "active") err-disputed)
        
        ;; Verify not expired
        (asserts! (< current-time (get expiration-time ip-data)) err-expired)
        
        ;; Process payment if price > 0
        (if (> price u0)
            (try! (stx-transfer? price new-owner tx-sender))
            true
        )
        
        ;; Record transfer history
        (map-set ownership-history 
            {ip-id: ip-id, transfer-id: transfer-id}
            {
                from: tx-sender,
                to: new-owner,
                transfer-time: current-time,
                transfer-price: price
            }
        )
        
        ;; Update transfer count
        (map-set transfer-count ip-id (+ transfer-id u1))
        
        ;; Update ownership
        (map-set ip-rights ip-id
            (merge ip-data {current-owner: new-owner})
        )
        
        (ok true)
    )
)

;; Grant license
(define-public (grant-license 
    (ip-id uint)
    (licensee principal)
    (duration-days uint)
    (license-type (string-ascii 64))
    (fee uint))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (current-time (unwrap! (get-time) (err u999)))
            (end-time (+ current-time (* duration-days u86400)))
        )
        ;; Verify ownership
        (asserts! (is-eq tx-sender (get current-owner ip-data)) err-unauthorized)
        
        ;; Verify active status
        (asserts! (is-eq (get status ip-data) "active") err-disputed)
        
        ;; Process license fee
        (if (> fee u0)
            (try! (stx-transfer? fee licensee tx-sender))
            true
        )
        
        ;; Create license
        (map-set licenses
            {ip-id: ip-id, licensee: licensee}
            {
                granted-by: tx-sender,
                start-time: current-time,
                end-time: end-time,
                license-type: license-type,
                fee-paid: fee,
                active: true
            }
        )
        
        (ok true)
    )
)

;; Revoke license
(define-public (revoke-license (ip-id uint) (licensee principal))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (license-data (unwrap! (map-get? licenses {ip-id: ip-id, licensee: licensee}) err-not-found))
        )
        ;; Verify ownership
        (asserts! (is-eq tx-sender (get current-owner ip-data)) err-unauthorized)
        
        ;; Revoke license
        (map-set licenses
            {ip-id: ip-id, licensee: licensee}
            (merge license-data {active: false})
        )
        
        (ok true)
    )
)

;; File dispute
(define-public (file-dispute 
    (ip-id uint)
    (filed-against principal)
    (reason (string-ascii 512)))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (current-time (unwrap! (get-time) (err u999)))
            (dispute-id (get-dispute-count ip-id))
        )
        ;; Create dispute
        (map-set disputes
            {ip-id: ip-id, dispute-id: dispute-id}
            {
                filed-by: tx-sender,
                filed-against: filed-against,
                filed-time: current-time,
                reason: reason,
                status: "pending",
                resolved-time: none
            }
        )
        
        ;; Update dispute count
        (map-set dispute-count ip-id (+ dispute-id u1))
        
        ;; Mark IP as disputed
        (map-set ip-rights ip-id
            (merge ip-data {status: "disputed"})
        )
        
        (ok dispute-id)
    )
)

;; Resolve dispute (owner only)
(define-public (resolve-dispute 
    (ip-id uint)
    (dispute-id uint)
    (resolution (string-ascii 20)))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (dispute-data (unwrap! (map-get? disputes {ip-id: ip-id, dispute-id: dispute-id}) err-not-found))
            (current-time (unwrap! (get-time) (err u999)))
        )
        ;; Only contract owner can resolve
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        ;; Update dispute
        (map-set disputes
            {ip-id: ip-id, dispute-id: dispute-id}
            (merge dispute-data {
                status: resolution,
                resolved-time: (some current-time)
            })
        )
        
        ;; If resolved favorably, restore active status
        (if (is-eq resolution "resolved")
            (map-set ip-rights ip-id
                (merge ip-data {status: "active"})
            )
            true
        )
        
        (ok true)
    )
)

;; Verify cross-chain registration
(define-public (verify-chain-registration
    (ip-id uint)
    (chain-identifier (string-ascii 64))
    (chain-address (string-ascii 128)))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (current-time (unwrap! (get-time) (err u999)))
        )
        ;; Verify ownership
        (asserts! (is-eq tx-sender (get current-owner ip-data)) err-unauthorized)
        
        ;; Record verification
        (map-set chain-verifications
            {chain-id: chain-identifier, ip-id: ip-id}
            {
                verified: true,
                verification-time: current-time,
                verifier: tx-sender,
                chain-address: chain-address
            }
        )
        
        (ok true)
    )
)

;; Pay royalty
(define-public (pay-royalty 
    (ip-id uint)
    (amount uint)
    (purpose (string-ascii 128)))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (current-time (unwrap! (get-time) (err u999)))
            (payment-id (default-to u0 (map-get? royalty-payment-count ip-id)))
        )
        ;; Transfer royalty to owner
        (try! (stx-transfer? amount tx-sender (get current-owner ip-data)))
        
        ;; Record payment
        (map-set royalty-payments
            {ip-id: ip-id, payment-id: payment-id}
            {
                payer: tx-sender,
                amount: amount,
                payment-time: current-time,
                purpose: purpose
            }
        )
        
        ;; Update payment count
        (map-set royalty-payment-count ip-id (+ payment-id u1))
        
        (ok true)
    )
)

;; Renew IP registration
(define-public (renew-ip-rights (ip-id uint) (additional-days uint))
    (let
        (
            (ip-data (unwrap! (map-get? ip-rights ip-id) err-not-found))
            (new-expiration (+ (get expiration-time ip-data) (* additional-days u86400)))
        )
        ;; Verify ownership
        (asserts! (is-eq tx-sender (get current-owner ip-data)) err-unauthorized)
        
        ;; Pay renewal fee
        (try! (stx-transfer? (var-get registry-fee) tx-sender contract-owner))
        
        ;; Update expiration
        (map-set ip-rights ip-id
            (merge ip-data {expiration-time: new-expiration})
        )
        
        (ok new-expiration)
    )
)

;; Admin function to update registry fee
(define-public (set-registry-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set registry-fee new-fee)
        (ok true)
    )
)

;; Helper function to get current time (using burn block height as proxy)
(define-private (get-time)
    (ok burn-block-height)
)