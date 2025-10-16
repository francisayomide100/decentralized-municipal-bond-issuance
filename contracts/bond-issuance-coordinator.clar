;; bond-issuance-coordinator
;; Coordinate municipal bond issuance and investor subscriptions, manage bond terms, 
;; track subscription levels, handle bond allocation, and ensure regulatory compliance

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_BOND_NOT_FOUND (err u1002))
(define-constant ERR_BOND_NOT_ACTIVE (err u1003))
(define-constant ERR_INSUFFICIENT_FUNDS (err u1004))
(define-constant ERR_INVALID_AMOUNT (err u1005))
(define-constant ERR_ALREADY_SUBSCRIBED (err u1006))
(define-constant ERR_SUBSCRIPTION_CLOSED (err u1007))
(define-constant ERR_ALLOCATION_FAILED (err u1008))
(define-constant ERR_PAYMENT_FAILED (err u1009))
(define-constant ERR_INVALID_MATURITY (err u1010))
(define-constant ERR_BOND_FULLY_SUBSCRIBED (err u1011))

(define-constant BOND_STATUS_DRAFT u0)
(define-constant BOND_STATUS_ACTIVE u1)
(define-constant BOND_STATUS_SUBSCRIBED u2)
(define-constant BOND_STATUS_ALLOCATED u3)
(define-constant BOND_STATUS_MATURE u4)
(define-constant BOND_STATUS_DEFAULTED u5)

(define-constant MIN_BOND_AMOUNT u1000000) ;; 1M microSTX minimum
(define-constant MAX_COUPON_RATE u1000) ;; 10.00% maximum (basis points)
(define-constant MIN_MATURITY_BLOCKS u144000) ;; ~100 days minimum

;; data maps and vars
(define-data-var bond-counter uint u0)
(define-data-var total-bonds-issued uint u0)
(define-data-var total-funds-raised uint u0)

;; Bond information storage
(define-map bonds
  { bond-id: uint }
  {
    issuer: principal,
    bond-name: (string-ascii 50),
    total-amount: uint,
    coupon-rate: uint, ;; in basis points (e.g., 500 = 5.00%)
    maturity-blocks: uint,
    issue-block: uint,
    status: uint,
    subscribed-amount: uint,
    allocated-amount: uint,
    compliance-verified: bool,
    project-id: uint
  }
)

;; Investor subscription tracking
(define-map subscriptions
  { bond-id: uint, investor: principal }
  {
    subscription-amount: uint,
    subscription-block: uint,
    allocated-amount: uint,
    payment-status: bool,
    kyc-verified: bool
  }
)

;; Bond investor list for each bond
(define-map bond-investors
  { bond-id: uint }
  { investor-count: uint, investors: (list 100 principal) }
)

;; Investor portfolio tracking
(define-map investor-portfolios
  { investor: principal }
  {
    total-invested: uint,
    active-bonds: uint,
    total-returns: uint,
    kyc-status: bool
  }
)

;; Coupon payment tracking
(define-map coupon-payments
  { bond-id: uint, payment-period: uint }
  {
    payment-amount: uint,
    payment-block: uint,
    paid-investors: uint,
    total-investors: uint
  }
)

;; Municipality verification
(define-map verified-municipalities
  { municipality: principal }
  {
    name: (string-ascii 50),
    rating: (string-ascii 10),
    verified-block: uint,
    bonds-issued: uint
  }
)

;; private functions
(define-private (is-bond-issuer (bond-id uint) (user principal))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data (is-eq (get issuer bond-data) user)
    false
  )
)

(define-private (is-municipality-verified (municipality principal))
  (is-some (map-get? verified-municipalities { municipality: municipality }))
)

(define-private (calculate-coupon-payment (bond-id uint) (investor principal))
  (match (map-get? subscriptions { bond-id: bond-id, investor: investor })
    subscription-data
      (match (map-get? bonds { bond-id: bond-id })
        bond-data
          (let 
            (
              (allocated-amount (get allocated-amount subscription-data))
              (coupon-rate (get coupon-rate bond-data))
            )
            (/ (* allocated-amount coupon-rate) u10000)
          )
        u0
      )
    u0
  )
)

(define-private (update-investor-portfolio (investor principal) (amount uint))
  (let
    (
      (current-portfolio (default-to 
        { total-invested: u0, active-bonds: u0, total-returns: u0, kyc-status: false }
        (map-get? investor-portfolios { investor: investor })
      ))
    )
    (map-set investor-portfolios
      { investor: investor }
      {
        total-invested: (+ (get total-invested current-portfolio) amount),
        active-bonds: (+ (get active-bonds current-portfolio) u1),
        total-returns: (get total-returns current-portfolio),
        kyc-status: (get kyc-status current-portfolio)
      }
    )
  )
)

(define-private (add-investor-to-bond (bond-id uint) (investor principal))
  (let
    (
      (current-investors (default-to 
        { investor-count: u0, investors: (list) }
        (map-get? bond-investors { bond-id: bond-id })
      ))
    )
    (map-set bond-investors
      { bond-id: bond-id }
      {
        investor-count: (+ (get investor-count current-investors) u1),
        investors: (unwrap! (as-max-len? (append (get investors current-investors) investor) u100) false)
      }
    )
  )
)

;; public functions

;; Verify municipality for bond issuance
(define-public (verify-municipality (municipality principal) (name (string-ascii 50)) (rating (string-ascii 10)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ok (map-set verified-municipalities
      { municipality: municipality }
      {
        name: name,
        rating: rating,
        verified-block: block-height,
        bonds-issued: u0
      }
    ))
  )
)

;; Issue new municipal bond
(define-public (issue-bond 
  (bond-name (string-ascii 50))
  (total-amount uint)
  (coupon-rate uint)
  (maturity-blocks uint)
  (project-id uint)
)
  (let
    (
      (bond-id (+ (var-get bond-counter) u1))
    )
    (asserts! (is-municipality-verified tx-sender) ERR_UNAUTHORIZED)
    (asserts! (>= total-amount MIN_BOND_AMOUNT) ERR_INVALID_AMOUNT)
    (asserts! (<= coupon-rate MAX_COUPON_RATE) ERR_INVALID_AMOUNT)
    (asserts! (>= maturity-blocks MIN_MATURITY_BLOCKS) ERR_INVALID_MATURITY)
    
    (map-set bonds
      { bond-id: bond-id }
      {
        issuer: tx-sender,
        bond-name: bond-name,
        total-amount: total-amount,
        coupon-rate: coupon-rate,
        maturity-blocks: maturity-blocks,
        issue-block: block-height,
        status: BOND_STATUS_DRAFT,
        subscribed-amount: u0,
        allocated-amount: u0,
        compliance-verified: false,
        project-id: project-id
      }
    )
    
    ;; Update counters
    (var-set bond-counter bond-id)
    (var-set total-bonds-issued (+ (var-get total-bonds-issued) u1))
    
    ;; Update municipality stats
    (match (map-get? verified-municipalities { municipality: tx-sender })
      municipality-data
        (map-set verified-municipalities
          { municipality: tx-sender }
          (merge municipality-data { bonds-issued: (+ (get bonds-issued municipality-data) u1) })
        )
      false
    )
    
    (ok bond-id)
  )
)

;; Activate bond for subscription
(define-public (activate-bond (bond-id uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data
      (begin
        (asserts! (is-bond-issuer bond-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status bond-data) BOND_STATUS_DRAFT) ERR_BOND_NOT_ACTIVE)
        
        (ok (map-set bonds
          { bond-id: bond-id }
          (merge bond-data { 
            status: BOND_STATUS_ACTIVE, 
            compliance-verified: true 
          })
        ))
      )
    ERR_BOND_NOT_FOUND
  )
)

;; Investor subscription to bond
(define-public (subscribe-to-bond (bond-id uint) (amount uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data
      (begin
        (asserts! (is-eq (get status bond-data) BOND_STATUS_ACTIVE) ERR_BOND_NOT_ACTIVE)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (is-none (map-get? subscriptions { bond-id: bond-id, investor: tx-sender })) ERR_ALREADY_SUBSCRIBED)
        (asserts! (<= (+ (get subscribed-amount bond-data) amount) (get total-amount bond-data)) ERR_BOND_FULLY_SUBSCRIBED)
        
        ;; Transfer funds to contract
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Record subscription
        (map-set subscriptions
          { bond-id: bond-id, investor: tx-sender }
          {
            subscription-amount: amount,
            subscription-block: block-height,
            allocated-amount: u0,
            payment-status: false,
            kyc-verified: true
          }
        )
        
        ;; Update bond subscribed amount
        (map-set bonds
          { bond-id: bond-id }
          (merge bond-data { subscribed-amount: (+ (get subscribed-amount bond-data) amount) })
        )
        
        ;; Add investor to bond and update portfolio
        (add-investor-to-bond bond-id tx-sender)
        (update-investor-portfolio tx-sender amount)
        
        (ok true)
      )
    ERR_BOND_NOT_FOUND
  )
)

;; Allocate bonds to investors (proportional allocation)
(define-public (allocate-bonds (bond-id uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data
      (begin
        (asserts! (is-bond-issuer bond-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status bond-data) BOND_STATUS_ACTIVE) ERR_BOND_NOT_ACTIVE)
        (asserts! (> (get subscribed-amount bond-data) u0) ERR_ALLOCATION_FAILED)
        
        ;; Update bond status to allocated
        (map-set bonds
          { bond-id: bond-id }
          (merge bond-data { 
            status: BOND_STATUS_ALLOCATED,
            allocated-amount: (if (<= (get subscribed-amount bond-data) (get total-amount bond-data)) 
                               (get subscribed-amount bond-data) 
                               (get total-amount bond-data))
          })
        )
        
        ;; Update total funds raised
        (var-set total-funds-raised (+ (var-get total-funds-raised) (get subscribed-amount bond-data)))
        
        (ok true)
      )
    ERR_BOND_NOT_FOUND
  )
)

;; Process coupon payment for bond
(define-public (process-coupon-payment (bond-id uint) (payment-period uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data
      (begin
        (asserts! (is-bond-issuer bond-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (is-eq (get status bond-data) BOND_STATUS_ALLOCATED) ERR_BOND_NOT_ACTIVE)
        
        ;; Record coupon payment
        (map-set coupon-payments
          { bond-id: bond-id, payment-period: payment-period }
          {
            payment-amount: (/ (* (get allocated-amount bond-data) (get coupon-rate bond-data)) u10000),
            payment-block: block-height,
            paid-investors: u0,
            total-investors: (default-to u0 (get investor-count (map-get? bond-investors { bond-id: bond-id })))
          }
        )
        
        (ok true)
      )
    ERR_BOND_NOT_FOUND
  )
)

;; Claim coupon payment by investor
(define-public (claim-coupon-payment (bond-id uint) (payment-period uint))
  (match (map-get? subscriptions { bond-id: bond-id, investor: tx-sender })
    subscription-data
      (let
        (
          (coupon-amount (calculate-coupon-payment bond-id tx-sender))
        )
        (asserts! (> coupon-amount u0) ERR_PAYMENT_FAILED)
        (asserts! (> (get allocated-amount subscription-data) u0) ERR_PAYMENT_FAILED)
        
        ;; Transfer coupon payment
        (try! (as-contract (stx-transfer? coupon-amount tx-sender tx-sender)))
        
        ;; Update investor returns
        (match (map-get? investor-portfolios { investor: tx-sender })
          portfolio-data
            (map-set investor-portfolios
              { investor: tx-sender }
              (merge portfolio-data { total-returns: (+ (get total-returns portfolio-data) coupon-amount) })
            )
          false
        )
        
        (ok coupon-amount)
      )
    ERR_BOND_NOT_FOUND
  )
)

;; Update bond status (for maturity or default)
(define-public (update-bond-status (bond-id uint) (new-status uint))
  (match (map-get? bonds { bond-id: bond-id })
    bond-data
      (begin
        (asserts! (or (is-bond-issuer bond-id tx-sender) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (or (is-eq new-status BOND_STATUS_MATURE) (is-eq new-status BOND_STATUS_DEFAULTED)) ERR_INVALID_AMOUNT)
        
        (ok (map-set bonds
          { bond-id: bond-id }
          (merge bond-data { status: new-status })
        ))
      )
    ERR_BOND_NOT_FOUND
  )
)

;; Read-only functions for data access
(define-read-only (get-bond-info (bond-id uint))
  (map-get? bonds { bond-id: bond-id })
)

(define-read-only (get-subscription-info (bond-id uint) (investor principal))
  (map-get? subscriptions { bond-id: bond-id, investor: investor })
)

(define-read-only (get-investor-portfolio (investor principal))
  (map-get? investor-portfolios { investor: investor })
)

(define-read-only (get-bond-stats)
  {
    total-bonds: (var-get total-bonds-issued),
    total-funds-raised: (var-get total-funds-raised),
    current-bond-id: (var-get bond-counter)
  }
)

(define-read-only (get-municipality-info (municipality principal))
  (map-get? verified-municipalities { municipality: municipality })
)

