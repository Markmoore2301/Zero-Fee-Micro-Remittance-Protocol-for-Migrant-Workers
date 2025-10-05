;; MicroRemit: Zero-Fee Micro-Remittance Protocol for Migrant Workers
;; A decentralized remittance system with batching, currency pools, and worker verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-batch-not-ready (err u106))
(define-constant err-batch-locked (err u107))
(define-constant err-invalid-recipient (err u108))
(define-constant err-pool-depleted (err u109))
(define-constant err-verification-failed (err u110))

;; Minimum amounts (in microSTX)
(define-constant min-remittance-amount u1000000) ;; 1 STX
(define-constant min-pool-contribution u10000000) ;; 10 STX

;; Data Variables
(define-data-var protocol-active bool true)
(define-data-var total-remittances-sent uint u0)
(define-data-var total-volume uint u0)
(define-data-var batch-counter uint u0)
(define-data-var liquidity-pool-balance uint u0)

;; Worker Registration
(define-map verified-workers
  principal
  {
    verified: bool,
    country-code: (string-ascii 2),
    registration-time: uint,
    total-sent: uint,
    total-received: uint,
    reputation-score: uint
  }
)

;; Recipient Registry
(define-map registered-recipients
  principal
  {
    worker-principal: principal,
    country-code: (string-ascii 2),
    verified: bool,
    registration-time: uint
  }
)

;; Remittance Requests (pending in batch)
(define-map remittance-requests
  {sender: principal, request-id: uint}
  {
    recipient: principal,
    amount: uint,
    currency-code: (string-ascii 3),
    batch-id: uint,
    timestamp: uint,
    processed: bool
  }
)

(define-data-var request-counter uint u0)

;; Batch Processing
(define-map remittance-batches
  uint
  {
    total-amount: uint,
    request-count: uint,
    created-at: uint,
    processed: bool,
    process-timestamp: uint
  }
)

;; Currency Exchange Pools (simulated liquidity pools)
(define-map currency-pools
  (string-ascii 3)
  {
    balance: uint,
    exchange-rate: uint, ;; rate * 1000000 for precision
    total-volume: uint,
    liquidity-providers: uint
  }
)

;; Liquidity Provider Positions
(define-map liquidity-positions
  {provider: principal, currency: (string-ascii 3)}
  {
    amount: uint,
    share-percentage: uint,
    deposit-time: uint
  }
)

;; Worker Performance Tracking
(define-map worker-stats
  principal
  {
    successful-remittances: uint,
    failed-remittances: uint,
    last-activity: uint,
    average-amount: uint
  }
)

;; Read-only functions

(define-read-only (get-worker-info (worker principal))
  (map-get? verified-workers worker)
)

(define-read-only (get-recipient-info (recipient principal))
  (map-get? registered-recipients recipient)
)

(define-read-only (get-remittance-request (sender principal) (request-id uint))
  (map-get? remittance-requests {sender: sender, request-id: request-id})
)

(define-read-only (get-batch-info (batch-id uint))
  (map-get? remittance-batches batch-id)
)

(define-read-only (get-currency-pool (currency (string-ascii 3)))
  (map-get? currency-pools currency)
)

(define-read-only (get-liquidity-position (provider principal) (currency (string-ascii 3)))
  (map-get? liquidity-positions {provider: provider, currency: currency})
)

(define-read-only (get-protocol-stats)
  (ok {
    active: (var-get protocol-active),
    total-remittances: (var-get total-remittances-sent),
    total-volume: (var-get total-volume),
    current-batch: (var-get batch-counter),
    pool-balance: (var-get liquidity-pool-balance)
  })
)

(define-read-only (calculate-exchange-amount (amount uint) (currency (string-ascii 3)))
  (match (map-get? currency-pools currency)
    pool (ok (/ (* amount (get exchange-rate pool)) u1000000))
    (err err-not-found)
  )
)

(define-read-only (get-worker-stats (worker principal))
  (map-get? worker-stats worker)
)

(define-read-only (is-worker-verified (worker principal))
  (match (map-get? verified-workers worker)
    worker-data (ok (get verified worker-data))
    (ok false)
  )
)

;; Public functions

;; Register as a verified worker
(define-public (register-worker (country-code (string-ascii 2)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (var-get protocol-active) err-unauthorized)
    (asserts! (is-none (map-get? verified-workers caller)) err-already-exists)
    
    (map-set verified-workers caller {
      verified: true,
      country-code: country-code,
      registration-time: u0,
      total-sent: u0,
      total-received: u0,
      reputation-score: u100
    })
    
    (map-set worker-stats caller {
      successful-remittances: u0,
      failed-remittances: u0,
      last-activity: u0,
      average-amount: u0
    })
    
    (ok true)
  )
)

;; Register a recipient (family member)
(define-public (register-recipient (recipient principal) (country-code (string-ascii 2)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (var-get protocol-active) err-unauthorized)
    (asserts! (is-some (map-get? verified-workers caller)) err-verification-failed)
    (asserts! (is-none (map-get? registered-recipients recipient)) err-already-exists)
    (asserts! (not (is-eq caller recipient)) err-invalid-recipient)
    
    (map-set registered-recipients recipient {
      worker-principal: caller,
      country-code: country-code,
      verified: true,
      registration-time: u0
    })
    
    (ok true)
  )
)

;; Create a remittance request
(define-public (create-remittance (recipient principal) (amount uint) (currency-code (string-ascii 3)))
  (let
    (
      (caller tx-sender)
      (request-id (+ (var-get request-counter) u1))
      (current-batch (var-get batch-counter))
      (worker-data (unwrap! (map-get? verified-workers caller) err-verification-failed))
    )
    (asserts! (var-get protocol-active) err-unauthorized)
    (asserts! (>= amount min-remittance-amount) err-invalid-amount)
    (asserts! (get verified worker-data) err-verification-failed)
    (asserts! (is-some (map-get? registered-recipients recipient)) err-invalid-recipient)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    ;; Create remittance request
    (map-set remittance-requests {sender: caller, request-id: request-id} {
      recipient: recipient,
      amount: amount,
      currency-code: currency-code,
      batch-id: current-batch,
      timestamp: u0,
      processed: false
    })
    
    ;; Update batch
    (match (map-get? remittance-batches current-batch)
      batch (map-set remittance-batches current-batch {
        total-amount: (+ (get total-amount batch) amount),
        request-count: (+ (get request-count batch) u1),
        created-at: (get created-at batch),
        processed: false,
        process-timestamp: u0
      })
      (map-set remittance-batches current-batch {
        total-amount: amount,
        request-count: u1,
        created-at: u0,
        processed: false,
        process-timestamp: u0
      })
    )
    
    ;; Update counters
    (var-set request-counter request-id)
    (var-set total-remittances-sent (+ (var-get total-remittances-sent) u1))
    (var-set total-volume (+ (var-get total-volume) amount))
    
    ;; Update worker stats
    (map-set verified-workers caller
      (merge worker-data {
        total-sent: (+ (get total-sent worker-data) amount)
      })
    )
    
    (ok request-id)
  )
)

;; Process remittance (send to recipient)
(define-public (process-remittance (sender principal) (request-id uint))
  (let
    (
      (request (unwrap! (map-get? remittance-requests {sender: sender, request-id: request-id}) err-not-found))
      (recipient (get recipient request))
      (amount (get amount request))
      (recipient-data (unwrap! (map-get? registered-recipients recipient) err-not-found))
    )
    (asserts! (var-get protocol-active) err-unauthorized)
    (asserts! (not (get processed request)) err-already-exists)
    (asserts! (is-eq (get worker-principal recipient-data) sender) err-unauthorized)
    
    ;; Transfer funds to recipient
    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    
    ;; Mark as processed
    (map-set remittance-requests {sender: sender, request-id: request-id}
      (merge request {processed: true})
    )
    
    ;; Update recipient worker stats
    (match (map-get? verified-workers recipient)
      worker-data (map-set verified-workers recipient
        (merge worker-data {
          total-received: (+ (get total-received worker-data) amount)
        })
      )
      true ;; Recipient not a worker, skip
    )
    
    ;; Update sender stats
    (match (map-get? worker-stats sender)
      stats (map-set worker-stats sender {
        successful-remittances: (+ (get successful-remittances stats) u1),
        failed-remittances: (get failed-remittances stats),
        last-activity: u0,
        average-amount: (/ (+ (* (get average-amount stats) (get successful-remittances stats)) amount)
                           (+ (get successful-remittances stats) u1))
      })
      true
    )
    
    (ok true)
  )
)

;; Process entire batch
(define-public (process-batch (batch-id uint))
  (let
    (
      (batch (unwrap! (map-get? remittance-batches batch-id) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get processed batch)) err-already-exists)
    
    (map-set remittance-batches batch-id
      (merge batch {
        processed: true,
        process-timestamp: u0
      })
    )
    
    ;; Start new batch
    (var-set batch-counter (+ batch-id u1))
    
    (ok true)
  )
)

;; Initialize currency pool
(define-public (initialize-currency-pool (currency (string-ascii 3)) (initial-rate uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? currency-pools currency)) err-already-exists)
    
    (map-set currency-pools currency {
      balance: u0,
      exchange-rate: initial-rate,
      total-volume: u0,
      liquidity-providers: u0
    })
    
    (ok true)
  )
)

;; Add liquidity to currency pool
(define-public (add-liquidity (currency (string-ascii 3)) (amount uint))
  (let
    (
      (caller tx-sender)
      (pool (unwrap! (map-get? currency-pools currency) err-not-found))
    )
    (asserts! (>= amount min-pool-contribution) err-invalid-amount)
    
    ;; Transfer funds
    (try! (stx-transfer? amount caller (as-contract tx-sender)))
    
    ;; Update pool
    (map-set currency-pools currency
      (merge pool {
        balance: (+ (get balance pool) amount),
        liquidity-providers: (+ (get liquidity-providers pool) u1)
      })
    )
    
    ;; Update provider position
    (match (map-get? liquidity-positions {provider: caller, currency: currency})
      position (map-set liquidity-positions {provider: caller, currency: currency}
        (merge position {
          amount: (+ (get amount position) amount)
        })
      )
      (map-set liquidity-positions {provider: caller, currency: currency} {
        amount: amount,
        share-percentage: u0, ;; Calculate separately
        deposit-time: u0
      })
    )
    
    (var-set liquidity-pool-balance (+ (var-get liquidity-pool-balance) amount))
    
    (ok true)
  )
)

;; Update exchange rate (governance function)
(define-public (update-exchange-rate (currency (string-ascii 3)) (new-rate uint))
  (let
    (
      (pool (unwrap! (map-get? currency-pools currency) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set currency-pools currency
      (merge pool {exchange-rate: new-rate})
    )
    
    (ok true)
  )
)

;; Emergency pause
(define-public (toggle-protocol)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set protocol-active (not (var-get protocol-active)))
    (ok (var-get protocol-active))
  )
)

;; Initialize contract with default currency pools
(define-private (initialize-default-pools)
  (begin
    (map-set currency-pools "USD" {
      balance: u0,
      exchange-rate: u1000000, ;; 1:1 for simplicity
      total-volume: u0,
      liquidity-providers: u0
    })
    (map-set currency-pools "EUR" {
      balance: u0,
      exchange-rate: u900000, ;; 0.9 STX per EUR
      total-volume: u0,
      liquidity-providers: u0
    })
    (map-set currency-pools "INR" {
      balance: u0,
      exchange-rate: u12000, ;; Example rate
      total-volume: u0,
      liquidity-providers: u0
    })
  )
)

;; Auto-initialize
(initialize-default-pools)