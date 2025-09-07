;; reit-token
;; Real Estate Investment Trust (REIT) Token Contract
;; Manages tokenized real estate assets with fractional ownership capabilities
;; Implements SIP-010 token standard for compatibility with wallets and exchanges

;; SIP-010 Token Trait (standard interface) - commented out for standalone deployment
;; (impl-trait 'SP3FBR2AGK5H9QBDH3EEN6DF8EK8JY7RX8QJ5SVTE.sip-010-trait-ft-standard.sip-010-trait)

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant TOKEN-NAME "Real Estate Investment Token")
(define-constant TOKEN-SYMBOL "REIT")
(define-constant TOKEN-DECIMALS u6)
(define-constant MAX-SUPPLY u100000000000000) ;; 100 billion tokens with 6 decimals

;; Error Constants
(define-constant ERR-UNAUTHORIZED (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-TOKEN-PAUSED (err u104))
(define-constant ERR-INVALID-RECIPIENT (err u105))
(define-constant ERR-EXCEEDS-MAX-SUPPLY (err u106))
(define-constant ERR-NOT-WHITELISTED (err u107))
(define-constant ERR-BLACKLISTED (err u108))
(define-constant ERR-TRANSFER-FROZEN (err u109))
(define-constant ERR-INVALID-PROPERTY (err u110))

;; Data Variables
(define-data-var token-supply uint u0)
(define-data-var contract-paused bool false)
(define-data-var transfers-frozen bool false)
(define-data-var require-whitelist bool true)
(define-data-var total-properties uint u0)
(define-data-var platform-fee-rate uint u100) ;; 1% in basis points
(define-data-var dividend-distributor-contract (optional principal) none)

;; Data Maps
;; Token balances
(define-map token-balances principal uint)

;; Transfer allowances for third-party transfers
(define-map allowances
  { owner: principal, spender: principal }
  uint
)

;; Whitelist for KYC/AML compliance
(define-map whitelist principal bool)

;; Blacklist for banned addresses
(define-map blacklist principal bool)

;; Property backing tokens
(define-map properties
  uint
  {
    property-id: (string-ascii 50),
    property-address: (string-ascii 200),
    total-value: uint,
    tokens-backed: uint,
    creation-date: uint,
    is-active: bool,
    ownership-percentage: uint
  }
)

;; Token holder information
(define-map token-holders
  principal
  {
    first-purchase-date: uint,
    total-purchased: uint,
    is-accredited: bool,
    country-code: (string-ascii 3)
  }
)

;; Transaction history for compliance
(define-map transaction-history
  uint
  {
    from: principal,
    to: principal,
    amount: uint,
    block-height: uint,
    transaction-type: (string-ascii 20)
  }
)

;; Property-to-token mapping
(define-map property-tokens
  uint
  (list 1000 uint)
)

;; Data Variables for tracking
(define-data-var transaction-counter uint u0)
(define-data-var property-counter uint u0)

;; Private Functions

;; Validate positive amount
(define-private (validate-positive-amount (amount uint))
  (> amount u0)
)

;; Check if address is whitelisted (if whitelist is required)
(define-private (is-address-allowed (address principal))
  (if (var-get require-whitelist)
    (default-to false (map-get? whitelist address))
    true
  )
)

;; Check if address is blacklisted
(define-private (is-address-blacklisted (address principal))
  (default-to false (map-get? blacklist address))
)

;; Update token holder information
(define-private (update-token-holder (holder principal) (amount uint) (is-new bool))
  (let (
    (existing-info (default-to 
      { first-purchase-date: u0, total-purchased: u0, is-accredited: false, country-code: "" }
      (map-get? token-holders holder)
    ))
  )
    (map-set token-holders holder {
      first-purchase-date: (if is-new block-height (get first-purchase-date existing-info)),
      total-purchased: (+ (get total-purchased existing-info) amount),
      is-accredited: (get is-accredited existing-info),
      country-code: (get country-code existing-info)
    })
  )
)

;; Record transaction for compliance tracking
(define-private (record-transaction (from principal) (to principal) (amount uint) (tx-type (string-ascii 20)))
  (let (
    (tx-id (+ (var-get transaction-counter) u1))
  )
    (var-set transaction-counter tx-id)
    (map-set transaction-history tx-id {
      from: from,
      to: to,
      amount: amount,
      block-height: block-height,
      transaction-type: tx-type
    })
    tx-id
  )
)

;; Update balance and sync with dividend distributor
(define-private (update-balance (holder principal) (new-balance uint))
  (begin
    (map-set token-balances holder new-balance)
    ;; Note: Dividend distributor sync would be handled externally
    ;; to avoid dynamic contract calls in this standalone version
    (ok true)
  )
)

;; Internal transfer function with all checks
(define-private (transfer-internal (sender principal) (recipient principal) (amount uint))
  (let (
    (sender-balance (get-balance sender))
  )
    ;; Validate transfer conditions
    (asserts! (not (var-get contract-paused)) ERR-TOKEN-PAUSED)
    (asserts! (not (var-get transfers-frozen)) ERR-TRANSFER-FROZEN)
    (asserts! (validate-positive-amount amount) ERR-INVALID-AMOUNT)
    (asserts! (>= sender-balance amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (is-address-allowed recipient) ERR-NOT-WHITELISTED)
    (asserts! (not (is-address-blacklisted sender)) ERR-BLACKLISTED)
    (asserts! (not (is-address-blacklisted recipient)) ERR-BLACKLISTED)
    
    ;; Update balances
    (map-set token-balances sender (- sender-balance amount))
    (map-set token-balances recipient (+ (get-balance recipient) amount))
    
    ;; Record transaction
    (record-transaction sender recipient amount "transfer")
    
    ;; Update token holder info for recipient
    (update-token-holder recipient amount (is-eq (get-balance recipient) amount))
    
    ;; Print event for external monitoring
    (print {
      event: "transfer",
      sender: sender,
      recipient: recipient,
      amount: amount,
      block: block-height
    })
    
    (ok true)
  )
)

;; SIP-010 Standard Functions

;; Get token name
(define-read-only (get-name)
  (ok TOKEN-NAME)
)

;; Get token symbol
(define-read-only (get-symbol)
  (ok TOKEN-SYMBOL)
)

;; Get token decimals
(define-read-only (get-decimals)
  (ok TOKEN-DECIMALS)
)

;; Get token balance
(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? token-balances account))
)

;; Get total supply
(define-read-only (get-total-supply)
  (ok (var-get token-supply))
)

;; Get token URI (metadata)
(define-read-only (get-token-uri)
  (ok (some "https://api.realestate-reit.com/token-metadata"))
)

;; Transfer tokens
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (is-eq tx-sender sender) ERR-UNAUTHORIZED)
    (try! (transfer-internal sender recipient amount))
    (match memo to-print (print to-print) 0x)
    (ok true)
  )
)

;; Additional Read-Only Functions

;; Get allowance for third-party transfers
(define-read-only (get-allowance (owner principal) (spender principal))
  (default-to u0 (map-get? allowances { owner: owner, spender: spender }))
)

;; Get property information
(define-read-only (get-property-info (property-id uint))
  (map-get? properties property-id)
)

;; Get token holder information
(define-read-only (get-token-holder-info (holder principal))
  (map-get? token-holders holder)
)

;; Get transaction history
(define-read-only (get-transaction-info (tx-id uint))
  (map-get? transaction-history tx-id)
)

;; Check if address is whitelisted
(define-read-only (is-whitelisted (address principal))
  (default-to false (map-get? whitelist address))
)

;; Check if address is blacklisted
(define-read-only (is-blacklisted (address principal))
  (default-to false (map-get? blacklist address))
)

;; Get contract status
(define-read-only (get-contract-status)
  {
    paused: (var-get contract-paused),
    transfers-frozen: (var-get transfers-frozen),
    require-whitelist: (var-get require-whitelist),
    total-supply: (var-get token-supply),
    total-properties: (var-get total-properties)
  }
)

;; Public Functions

;; Mint tokens (owner only, backed by real estate)
(define-public (mint (recipient principal) (amount uint) (property-id uint))
  (let (
    (new-supply (+ (var-get token-supply) amount))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (not (var-get contract-paused)) ERR-TOKEN-PAUSED)
    (asserts! (validate-positive-amount amount) ERR-INVALID-AMOUNT)
    (asserts! (<= new-supply MAX-SUPPLY) ERR-EXCEEDS-MAX-SUPPLY)
    (asserts! (is-address-allowed recipient) ERR-NOT-WHITELISTED)
    (asserts! (not (is-address-blacklisted recipient)) ERR-BLACKLISTED)
    
    ;; Verify property backing exists
    (asserts! (is-some (map-get? properties property-id)) ERR-INVALID-PROPERTY)
    
    ;; Update supply and balance
    (var-set token-supply new-supply)
    (map-set token-balances recipient (+ (get-balance recipient) amount))
    
    ;; Record transaction and update holder info
    (record-transaction CONTRACT-OWNER recipient amount "mint")
    (update-token-holder recipient amount (is-eq (get-balance recipient) amount))
    
    ;; Print mint event
    (print {
      event: "mint",
      recipient: recipient,
      amount: amount,
      property-id: property-id,
      new-supply: new-supply
    })
    
    (ok true)
  )
)

;; Burn tokens (owner only)
(define-public (burn (amount uint) (holder principal))
  (let (
    (holder-balance (get-balance holder))
    (new-supply (- (var-get token-supply) amount))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (validate-positive-amount amount) ERR-INVALID-AMOUNT)
    (asserts! (>= holder-balance amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Update supply and balance
    (var-set token-supply new-supply)
    (map-set token-balances holder (- holder-balance amount))
    
    ;; Record transaction
    (record-transaction holder CONTRACT-OWNER amount "burn")
    
    ;; Print burn event
    (print {
      event: "burn",
      holder: holder,
      amount: amount,
      new-supply: new-supply
    })
    
    (ok true)
  )
)

;; Add property backing
(define-public (add-property 
  (property-id-string (string-ascii 50))
  (property-address (string-ascii 200))
  (total-value uint)
  (ownership-percentage uint))
  (let (
    (property-id (+ (var-get property-counter) u1))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (> total-value u0) ERR-INVALID-AMOUNT)
    (asserts! (<= ownership-percentage u100) ERR-INVALID-AMOUNT)
    
    ;; Add property record
    (var-set property-counter property-id)
    (var-set total-properties (+ (var-get total-properties) u1))
    
    (map-set properties property-id {
      property-id: property-id-string,
      property-address: property-address,
      total-value: total-value,
      tokens-backed: u0,
      creation-date: block-height,
      is-active: true,
      ownership-percentage: ownership-percentage
    })
    
    (ok property-id)
  )
)

;; Approve third-party transfers
(define-public (approve (spender principal) (amount uint))
  (begin
    (asserts! (not (var-get contract-paused)) ERR-TOKEN-PAUSED)
    (map-set allowances { owner: tx-sender, spender: spender } amount)
    
    (print {
      event: "approval",
      owner: tx-sender,
      spender: spender,
      amount: amount
    })
    
    (ok true)
  )
)

;; Transfer from approved amount
(define-public (transfer-from (sender principal) (recipient principal) (amount uint))
  (let (
    (current-allowance (get-allowance sender tx-sender))
  )
    (asserts! (>= current-allowance amount) ERR-INSUFFICIENT-BALANCE)
    
    ;; Update allowance
    (map-set allowances 
      { owner: sender, spender: tx-sender } 
      (- current-allowance amount)
    )
    
    ;; Perform transfer
    (transfer-internal sender recipient amount)
  )
)

;; Administrative Functions (Owner Only)

;; Manage whitelist
(define-public (add-to-whitelist (address principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set whitelist address true)
    (ok true)
  )
)

(define-public (remove-from-whitelist (address principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-delete whitelist address)
    (ok true)
  )
)

;; Manage blacklist
(define-public (add-to-blacklist (address principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-set blacklist address true)
    (ok true)
  )
)

(define-public (remove-from-blacklist (address principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (map-delete blacklist address)
    (ok true)
  )
)

;; Emergency controls
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused true)
    (ok true)
  )
)

(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused false)
    (ok true)
  )
)

(define-public (freeze-transfers)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set transfers-frozen true)
    (ok true)
  )
)

(define-public (unfreeze-transfers)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set transfers-frozen false)
    (ok true)
  )
)

;; Set dividend distributor contract
(define-public (set-dividend-distributor (contract-address principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set dividend-distributor-contract (some contract-address))
    (ok true)
  )
)
