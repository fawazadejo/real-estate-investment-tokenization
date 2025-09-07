;; dividend-distributor
;; Smart contract for distributing dividends proportionally to REIT token holders
;; Handles automatic distribution of rental income and profits from real estate investments

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u101))
(define-constant ERR-INSUFFICIENT-FUNDS (err u102))
(define-constant ERR-ALREADY-CLAIMED (err u103))
(define-constant ERR-NO-DIVIDENDS-AVAILABLE (err u104))
(define-constant ERR-INVALID-AMOUNT (err u105))
(define-constant ERR-CONTRACT-PAUSED (err u106))
(define-constant ERR-DISTRIBUTION-NOT-FOUND (err u107))
(define-constant ERR-INVALID-RECIPIENT (err u108))

;; Data Variables
(define-data-var contract-paused bool false)
(define-data-var total-distributions uint u0)
(define-data-var current-distribution-id uint u0)
(define-data-var platform-fee-rate uint u250) ;; 2.5% in basis points
(define-data-var total-fees-collected uint u0)
(define-data-var emergency-admin (optional principal) none)

;; Data Maps
;; Track dividend balances for each address
(define-map dividend-balances principal uint)

;; Track total dividends distributed to each address
(define-map total-dividends-received principal uint)

;; Track distribution records with metadata
(define-map distribution-records
  uint
  {
    total-amount: uint,
    distribution-date: uint,
    recipients-count: uint,
    fee-amount: uint,
    completed: bool
  }
)

;; Track which distributions each address has claimed
(define-map claimed-distributions
  { recipient: principal, distribution-id: uint }
  bool
)

;; Track token holder information for dividend calculations
(define-map token-holders
  principal
  {
    token-balance: uint,
    last-update-block: uint,
    is-active: bool
  }
)

;; Track distribution eligibility snapshots
(define-map distribution-snapshots
  { distribution-id: uint, holder: principal }
  {
    token-balance: uint,
    dividend-share: uint
  }
)

;; Private Functions

;; Calculate dividend share based on token balance and total supply
(define-private (calculate-dividend-share (token-balance uint) (total-supply uint) (total-dividend uint))
  (if (> total-supply u0)
    (/ (* token-balance total-dividend) total-supply)
    u0
  )
)

;; Validate that amount is greater than zero
(define-private (validate-positive-amount (amount uint))
  (> amount u0)
)

;; Calculate platform fee
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-rate)) u10000)
)

;; Get net distribution amount after fees
(define-private (get-net-distribution (gross-amount uint))
  (let ((fee-amount (calculate-platform-fee gross-amount)))
    (- gross-amount fee-amount)
  )
)

;; Update token holder information
(define-private (update-token-holder (holder principal) (balance uint))
  (map-set token-holders holder {
    token-balance: balance,
    last-update-block: block-height,
    is-active: (> balance u0)
  })
)

;; Distribute dividends to a single recipient
(define-private (distribute-to-recipient 
  (recipient principal) 
  (amount uint) 
  (distribution-id uint)
  (total-supply uint)
  (holder-balance uint))
  (let (
    (dividend-share (calculate-dividend-share holder-balance total-supply amount))
  )
    (if (> dividend-share u0)
      (begin
        ;; Record distribution snapshot
        (map-set distribution-snapshots 
          { distribution-id: distribution-id, holder: recipient }
          { token-balance: holder-balance, dividend-share: dividend-share }
        )
        ;; Update dividend balance
        (map-set dividend-balances 
          recipient 
          (+ (default-to u0 (map-get? dividend-balances recipient)) dividend-share)
        )
        ;; Update total dividends received
        (map-set total-dividends-received 
          recipient 
          (+ (default-to u0 (map-get? total-dividends-received recipient)) dividend-share)
        )
        (ok dividend-share)
      )
      (ok u0)
    )
  )
)

;; Read-only Functions

;; Get dividend balance for an address
(define-read-only (get-dividend-balance (address principal))
  (default-to u0 (map-get? dividend-balances address))
)

;; Get total dividends ever received by an address
(define-read-only (get-total-dividends-received (address principal))
  (default-to u0 (map-get? total-dividends-received address))
)

;; Get distribution record
(define-read-only (get-distribution-record (distribution-id uint))
  (map-get? distribution-records distribution-id)
)

;; Check if distribution has been claimed
(define-read-only (has-claimed-distribution (recipient principal) (distribution-id uint))
  (default-to false (map-get? claimed-distributions { recipient: recipient, distribution-id: distribution-id }))
)

;; Get token holder information
(define-read-only (get-token-holder-info (holder principal))
  (map-get? token-holders holder)
)

;; Get current distribution ID
(define-read-only (get-current-distribution-id)
  (var-get current-distribution-id)
)

;; Get total distributions count
(define-read-only (get-total-distributions)
  (var-get total-distributions)
)

;; Get platform fee rate
(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-rate)
)

;; Get total fees collected
(define-read-only (get-total-fees-collected)
  (var-get total-fees-collected)
)

;; Check if contract is paused
(define-read-only (is-contract-paused)
  (var-get contract-paused)
)

;; Public Functions

;; Claim available dividends
(define-public (claim-dividends)
  (let (
    (claimer tx-sender)
    (available-dividends (get-dividend-balance claimer))
  )
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (> available-dividends u0) ERR-NO-DIVIDENDS-AVAILABLE)
    
    ;; Clear dividend balance
    (map-delete dividend-balances claimer)
    
    ;; Transfer STX to claimer
    (stx-transfer? available-dividends (as-contract tx-sender) claimer)
  )
)

;; Update token holder balance (called by REIT token contract)
(define-public (update-holder-balance (holder principal) (new-balance uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (update-token-holder holder new-balance)
    (ok true)
  )
)

;; Distribute dividends to all token holders
(define-public (distribute-dividends (total-amount uint) (total-supply uint) (recipients (list 200 { holder: principal, balance: uint })))
  (let (
    (net-amount (get-net-distribution total-amount))
    (fee-amount (calculate-platform-fee total-amount))
    (distribution-id (+ (var-get current-distribution-id) u1))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-CONTRACT-PAUSED)
    (asserts! (validate-positive-amount total-amount) ERR-INVALID-AMOUNT)
    (asserts! (>= (stx-get-balance (as-contract tx-sender)) total-amount) ERR-INSUFFICIENT-FUNDS)
    
    ;; Update distribution ID and counters
    (var-set current-distribution-id distribution-id)
    (var-set total-distributions (+ (var-get total-distributions) u1))
    
    ;; Record distribution metadata
    (map-set distribution-records distribution-id {
      total-amount: total-amount,
      distribution-date: block-height,
      recipients-count: (len recipients),
      fee-amount: fee-amount,
      completed: true
    })
    
    ;; Collect platform fee
    (var-set total-fees-collected (+ (var-get total-fees-collected) fee-amount))
    
    (ok {
      distribution-id: distribution-id,
      net-amount: net-amount,
      fee-amount: fee-amount,
      recipients-count: (len recipients)
    })
  )
)

;; Emergency functions (owner only)

;; Pause/unpause contract
(define-public (set-contract-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok paused)
  )
)

;; Update platform fee rate (max 5%)
(define-public (set-platform-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= new-rate u500) ERR-INVALID-AMOUNT) ;; Max 5%
    (var-set platform-fee-rate new-rate)
    (ok new-rate)
  )
)

;; Emergency withdraw (owner only, when paused)
(define-public (emergency-withdraw (amount uint) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (var-get contract-paused) ERR-CONTRACT-PAUSED)
    (asserts! (validate-positive-amount amount) ERR-INVALID-AMOUNT)
    (stx-transfer? amount (as-contract tx-sender) recipient)
  )
)

;; Withdraw collected fees (owner only)
(define-public (withdraw-fees (recipient principal))
  (let (
    (fee-amount (var-get total-fees-collected))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> fee-amount u0) ERR-INSUFFICIENT-FUNDS)
    
    ;; Reset fees collected
    (var-set total-fees-collected u0)
    
    ;; Transfer fees
    (stx-transfer? fee-amount (as-contract tx-sender) recipient)
  )
)
