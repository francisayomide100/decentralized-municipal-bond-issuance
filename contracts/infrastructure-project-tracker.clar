;; infrastructure-project-tracker
;; Track infrastructure project progress funded by municipal bonds, monitor project milestones,
;; verify fund utilization, calculate project ROI, and provide investor reporting

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u2001))
(define-constant ERR_PROJECT_NOT_FOUND (err u2002))
(define-constant ERR_MILESTONE_NOT_FOUND (err u2003))
(define-constant ERR_INVALID_STATUS (err u2004))
(define-constant ERR_INVALID_AMOUNT (err u2005))
(define-constant ERR_PROJECT_COMPLETED (err u2006))
(define-constant ERR_MILESTONE_ALREADY_COMPLETED (err u2007))
(define-constant ERR_INSUFFICIENT_BUDGET (err u2008))
(define-constant ERR_INVALID_MILESTONE (err u2009))
(define-constant ERR_PROJECT_NOT_ACTIVE (err u2010))
(define-constant ERR_VERIFICATION_FAILED (err u2011))

(define-constant PROJECT_STATUS_PLANNED u0)
(define-constant PROJECT_STATUS_ACTIVE u1)
(define-constant PROJECT_STATUS_ON_HOLD u2)
(define-constant PROJECT_STATUS_COMPLETED u3)
(define-constant PROJECT_STATUS_CANCELLED u4)
(define-constant PROJECT_STATUS_OVERBUDGET u5)

(define-constant MILESTONE_STATUS_PENDING u0)
(define-constant MILESTONE_STATUS_IN_PROGRESS u1)
(define-constant MILESTONE_STATUS_COMPLETED u2)
(define-constant MILESTONE_STATUS_DELAYED u3)
(define-constant MILESTONE_STATUS_CANCELLED u4)

(define-constant MIN_PROJECT_BUDGET u500000) ;; 500K microSTX minimum
(define-constant MAX_MILESTONES u50) ;; Maximum milestones per project
(define-constant COMPLETION_THRESHOLD u9500) ;; 95% completion threshold

;; data vars
(define-data-var project-counter uint u0)
(define-data-var total-projects uint u0)
(define-data-var total-budget-allocated uint u0)
(define-data-var total-funds-utilized uint u0)

;; Project information storage
(define-map projects
  { project-id: uint }
  {
    bond-id: uint,
    project-manager: principal,
    project-name: (string-ascii 100),
    project-type: (string-ascii 50),
    total-budget: uint,
    allocated-budget: uint,
    utilized-budget: uint,
    start-block: uint,
    planned-end-block: uint,
    actual-end-block: uint,
    status: uint,
    completion-percentage: uint,
    milestone-count: uint,
    verified-milestones: uint,
    roi-calculated: uint
  }
)

;; Project milestone tracking
(define-map milestones
  { project-id: uint, milestone-id: uint }
  {
    milestone-name: (string-ascii 100),
    milestone-description: (string-ascii 200),
    planned-completion-block: uint,
    actual-completion-block: uint,
    budget-allocation: uint,
    actual-cost: uint,
    status: uint,
    verification-required: bool,
    verified: bool,
    verifier: (optional principal)
  }
)

;; Fund utilization tracking
(define-map fund-utilization
  { project-id: uint, utilization-id: uint }
  {
    expenditure-type: (string-ascii 50),
    amount: uint,
    recipient: principal,
    utilization-block: uint,
    milestone-id: uint,
    verified: bool,
    documentation: (string-ascii 200)
  }
)

;; ROI calculation data
(define-map roi-metrics
  { project-id: uint }
  {
    initial-investment: uint,
    current-value: uint,
    annual-benefits: uint,
    maintenance-costs: uint,
    roi-percentage: uint,
    payback-period: uint,
    calculation-block: uint
  }
)

;; Investor reporting data
(define-map investor-reports
  { project-id: uint, report-period: uint }
  {
    report-date: uint,
    progress-percentage: uint,
    budget-utilization: uint,
    milestones-completed: uint,
    total-milestones: uint,
    issues-identified: uint,
    next-milestone-date: uint,
    report-summary: (string-ascii 500)
  }
)

;; Project stakeholder tracking
(define-map project-stakeholders
  { project-id: uint }
  { 
    stakeholder-count: uint, 
    stakeholders: (list 20 principal),
    bond-investors: (list 100 principal)
  }
)

;; Compliance and verification tracking
(define-map compliance-records
  { project-id: uint, compliance-check: uint }
  {
    compliance-type: (string-ascii 50),
    check-date: uint,
    compliant: bool,
    auditor: principal,
    findings: (string-ascii 300),
    corrective-actions: (string-ascii 300)
  }
)

;; private functions
(define-private (is-project-manager (project-id uint) (user principal))
  (match (map-get? projects { project-id: project-id })
    project-data (is-eq (get project-manager project-data) user)
    false
  )
)

(define-private (is-authorized-verifier (project-id uint) (user principal))
  (or 
    (is-project-manager project-id user)
    (is-eq user CONTRACT_OWNER)
  )
)

(define-private (calculate-completion-percentage (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project-data
      (let
        (
          (total-milestones (get milestone-count project-data))
          (verified-milestones (get verified-milestones project-data))
        )
        (if (> total-milestones u0)
          (/ (* verified-milestones u10000) total-milestones)
          u0
        )
      )
    u0
  )
)

(define-private (update-project-progress (project-id uint))
  (match (map-get? projects { project-id: project-id })
    project-data
      (let
        (
          (new-completion (calculate-completion-percentage project-id))
        )
        (map-set projects
          { project-id: project-id }
          (merge project-data {
            completion-percentage: new-completion,
            status: (if (>= new-completion COMPLETION_THRESHOLD) PROJECT_STATUS_COMPLETED (get status project-data))
          })
        )
      )
    false
  )
)

(define-private (add-stakeholder-to-project (project-id uint) (stakeholder principal))
  (let
    (
      (current-stakeholders (default-to 
        { stakeholder-count: u0, stakeholders: (list), bond-investors: (list) }
        (map-get? project-stakeholders { project-id: project-id })
      ))
    )
    (map-set project-stakeholders
      { project-id: project-id }
      {
        stakeholder-count: (+ (get stakeholder-count current-stakeholders) u1),
        stakeholders: (unwrap! (as-max-len? (append (get stakeholders current-stakeholders) stakeholder) u20) false),
        bond-investors: (get bond-investors current-stakeholders)
      }
    )
  )
)

(define-private (calculate-roi (project-id uint) (annual-benefits uint) (maintenance-costs uint))
  (match (map-get? projects { project-id: project-id })
    project-data
      (let
        (
          (initial-investment (get total-budget project-data))
          (net-annual-benefit (- annual-benefits maintenance-costs))
          (roi-percentage (if (> initial-investment u0) 
                           (/ (* net-annual-benefit u10000) initial-investment) 
                           u0))
          (payback-period (if (> net-annual-benefit u0) 
                           (/ initial-investment net-annual-benefit) 
                           u0))
        )
        { 
          roi: roi-percentage, 
          payback: payback-period 
        }
      )
    { roi: u0, payback: u0 }
  )
)

;; public functions

;; Create new infrastructure project
(define-public (create-project 
  (bond-id uint)
  (project-name (string-ascii 100))
  (project-type (string-ascii 50))
  (total-budget uint)
  (planned-end-block uint)
)
  (let
    (
      (project-id (+ (var-get project-counter) u1))
    )
    (asserts! (>= total-budget MIN_PROJECT_BUDGET) ERR_INVALID_AMOUNT)
    (asserts! (> planned-end-block block-height) ERR_INVALID_STATUS)
    
    (map-set projects
      { project-id: project-id }
      {
        bond-id: bond-id,
        project-manager: tx-sender,
        project-name: project-name,
        project-type: project-type,
        total-budget: total-budget,
        allocated-budget: u0,
        utilized-budget: u0,
        start-block: block-height,
        planned-end-block: planned-end-block,
        actual-end-block: u0,
        status: PROJECT_STATUS_PLANNED,
        completion-percentage: u0,
        milestone-count: u0,
        verified-milestones: u0,
        roi-calculated: u0
      }
    )
    
    ;; Update counters
    (var-set project-counter project-id)
    (var-set total-projects (+ (var-get total-projects) u1))
    (var-set total-budget-allocated (+ (var-get total-budget-allocated) total-budget))
    
    ;; Add project manager as stakeholder
    (add-stakeholder-to-project project-id tx-sender)
    
    (ok project-id)
  )
)

;; Add milestone to project
(define-public (add-milestone
  (project-id uint)
  (milestone-name (string-ascii 100))
  (milestone-description (string-ascii 200))
  (planned-completion-block uint)
  (budget-allocation uint)
  (verification-required bool)
)
  (match (map-get? projects { project-id: project-id })
    project-data
      (let
        (
          (milestone-id (+ (get milestone-count project-data) u1))
        )
        (asserts! (is-project-manager project-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (< (get milestone-count project-data) MAX_MILESTONES) ERR_INVALID_MILESTONE)
        (asserts! (> planned-completion-block block-height) ERR_INVALID_STATUS)
        (asserts! (<= (+ (get allocated-budget project-data) budget-allocation) (get total-budget project-data)) ERR_INSUFFICIENT_BUDGET)
        
        ;; Add milestone
        (map-set milestones
          { project-id: project-id, milestone-id: milestone-id }
          {
            milestone-name: milestone-name,
            milestone-description: milestone-description,
            planned-completion-block: planned-completion-block,
            actual-completion-block: u0,
            budget-allocation: budget-allocation,
            actual-cost: u0,
            status: MILESTONE_STATUS_PENDING,
            verification-required: verification-required,
            verified: false,
            verifier: none
          }
        )
        
        ;; Update project milestone count and allocated budget
        (map-set projects
          { project-id: project-id }
          (merge project-data {
            milestone-count: milestone-id,
            allocated-budget: (+ (get allocated-budget project-data) budget-allocation)
          })
        )
        
        (ok milestone-id)
      )
    ERR_PROJECT_NOT_FOUND
  )
)

;; Update milestone status and progress
(define-public (update-milestone
  (project-id uint)
  (milestone-id uint)
  (new-status uint)
  (actual-cost uint)
)
  (match (map-get? milestones { project-id: project-id, milestone-id: milestone-id })
    milestone-data
      (begin
        (asserts! (is-project-manager project-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (<= new-status MILESTONE_STATUS_CANCELLED) ERR_INVALID_STATUS)
        (asserts! (not (is-eq (get status milestone-data) MILESTONE_STATUS_COMPLETED)) ERR_MILESTONE_ALREADY_COMPLETED)
        
        ;; Update milestone
        (map-set milestones
          { project-id: project-id, milestone-id: milestone-id }
          (merge milestone-data {
            status: new-status,
            actual-cost: actual-cost,
            actual-completion-block: (if (is-eq new-status MILESTONE_STATUS_COMPLETED) block-height (get actual-completion-block milestone-data))
          })
        )
        
        ;; Update project progress if milestone completed
        (if (is-eq new-status MILESTONE_STATUS_COMPLETED)
          (begin
            (update-project-progress project-id)
            (match (map-get? projects { project-id: project-id })
              project-data
                (map-set projects
                  { project-id: project-id }
                  (merge project-data { utilized-budget: (+ (get utilized-budget project-data) actual-cost) })
                )
              false
            )
          )
          true
        )
        
        (ok true)
      )
    ERR_MILESTONE_NOT_FOUND
  )
)

;; Verify milestone completion
(define-public (verify-milestone
  (project-id uint)
  (milestone-id uint)
  (verification-passed bool)
)
  (match (map-get? milestones { project-id: project-id, milestone-id: milestone-id })
    milestone-data
      (begin
        (asserts! (is-authorized-verifier project-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (get verification-required milestone-data) ERR_VERIFICATION_FAILED)
        (asserts! (is-eq (get status milestone-data) MILESTONE_STATUS_COMPLETED) ERR_INVALID_STATUS)
        
        ;; Update milestone verification
        (map-set milestones
          { project-id: project-id, milestone-id: milestone-id }
          (merge milestone-data {
            verified: verification-passed,
            verifier: (some tx-sender)
          })
        )
        
        ;; Update project verified milestones count
        (if verification-passed
          (match (map-get? projects { project-id: project-id })
            project-data
              (map-set projects
                { project-id: project-id }
                (merge project-data { verified-milestones: (+ (get verified-milestones project-data) u1) })
              )
            false
          )
          true
        )
        
        (ok verification-passed)
      )
    ERR_MILESTONE_NOT_FOUND
  )
)

;; Record fund utilization
(define-public (record-fund-utilization
  (project-id uint)
  (utilization-id uint)
  (expenditure-type (string-ascii 50))
  (amount uint)
  (recipient principal)
  (milestone-id uint)
  (documentation (string-ascii 200))
)
  (begin
    (asserts! (is-project-manager project-id tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (map-set fund-utilization
      { project-id: project-id, utilization-id: utilization-id }
      {
        expenditure-type: expenditure-type,
        amount: amount,
        recipient: recipient,
        utilization-block: block-height,
        milestone-id: milestone-id,
        verified: false,
        documentation: documentation
      }
    )
    
    ;; Update total funds utilized
    (var-set total-funds-utilized (+ (var-get total-funds-utilized) amount))
    
    (ok true)
  )
)

;; Calculate and store project ROI
(define-public (calculate-project-roi
  (project-id uint)
  (current-value uint)
  (annual-benefits uint)
  (maintenance-costs uint)
)
  (match (map-get? projects { project-id: project-id })
    project-data
      (begin
        (asserts! (is-project-manager project-id tx-sender) ERR_UNAUTHORIZED)
        (asserts! (>= (get completion-percentage project-data) COMPLETION_THRESHOLD) ERR_PROJECT_NOT_ACTIVE)
        
        (let
          (
            (roi-calc (calculate-roi project-id annual-benefits maintenance-costs))
          )
          
          (map-set roi-metrics
            { project-id: project-id }
            {
              initial-investment: (get total-budget project-data),
              current-value: current-value,
              annual-benefits: annual-benefits,
              maintenance-costs: maintenance-costs,
              roi-percentage: (get roi roi-calc),
              payback-period: (get payback roi-calc),
              calculation-block: block-height
            }
          )
          
          ;; Update project ROI calculated flag
          (map-set projects
            { project-id: project-id }
            (merge project-data { roi-calculated: (get roi roi-calc) })
          )
          
          (ok (get roi roi-calc))
        )
      )
    ERR_PROJECT_NOT_FOUND
  )
)

;; Generate investor report
(define-public (generate-investor-report
  (project-id uint)
  (report-period uint)
  (issues-identified uint)
  (next-milestone-date uint)
  (report-summary (string-ascii 500))
)
  (match (map-get? projects { project-id: project-id })
    project-data
      (begin
        (asserts! (is-project-manager project-id tx-sender) ERR_UNAUTHORIZED)
        
        (map-set investor-reports
          { project-id: project-id, report-period: report-period }
          {
            report-date: block-height,
            progress-percentage: (get completion-percentage project-data),
            budget-utilization: (get utilized-budget project-data),
            milestones-completed: (get verified-milestones project-data),
            total-milestones: (get milestone-count project-data),
            issues-identified: issues-identified,
            next-milestone-date: next-milestone-date,
            report-summary: report-summary
          }
        )
        
        (ok true)
      )
    ERR_PROJECT_NOT_FOUND
  )
)

;; Update project status
(define-public (update-project-status (project-id uint) (new-status uint))
  (match (map-get? projects { project-id: project-id })
    project-data
      (begin
        (asserts! (or (is-project-manager project-id tx-sender) (is-eq tx-sender CONTRACT_OWNER)) ERR_UNAUTHORIZED)
        (asserts! (<= new-status PROJECT_STATUS_OVERBUDGET) ERR_INVALID_STATUS)
        
        (ok (map-set projects
          { project-id: project-id }
          (merge project-data {
            status: new-status,
            actual-end-block: (if (is-eq new-status PROJECT_STATUS_COMPLETED) block-height (get actual-end-block project-data))
          })
        ))
      )
    ERR_PROJECT_NOT_FOUND
  )
)

;; Read-only functions for data access
(define-read-only (get-project-info (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-milestone-info (project-id uint) (milestone-id uint))
  (map-get? milestones { project-id: project-id, milestone-id: milestone-id })
)

(define-read-only (get-project-roi (project-id uint))
  (map-get? roi-metrics { project-id: project-id })
)

(define-read-only (get-investor-report (project-id uint) (report-period uint))
  (map-get? investor-reports { project-id: project-id, report-period: report-period })
)

(define-read-only (get-fund-utilization (project-id uint) (utilization-id uint))
  (map-get? fund-utilization { project-id: project-id, utilization-id: utilization-id })
)

(define-read-only (get-project-stats)
  {
    total-projects: (var-get total-projects),
    total-budget: (var-get total-budget-allocated),
    total-utilized: (var-get total-funds-utilized),
    current-project-id: (var-get project-counter)
  }
)

(define-read-only (get-project-stakeholders (project-id uint))
  (map-get? project-stakeholders { project-id: project-id })
)

