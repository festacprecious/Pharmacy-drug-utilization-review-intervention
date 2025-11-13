;; DUR Intervention Coordinator Contract
;; Manages drug utilization review interventions, prescriber communication, and outcome tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-invalid-input (err u105))

;; Intervention status codes
(define-constant status-pending u1)
(define-constant status-prescriber-contacted u2)
(define-constant status-accepted u3)
(define-constant status-rejected u4)
(define-constant status-modified u5)
(define-constant status-monitoring u6)
(define-constant status-completed u7)

;; Problem type codes
(define-constant problem-drug-interaction u1)
(define-constant problem-inappropriate-dose u2)
(define-constant problem-contraindication u3)
(define-constant problem-duplicate-therapy u4)
(define-constant problem-allergy u5)
(define-constant problem-age-related u6)
(define-constant problem-renal-adjustment u7)
(define-constant problem-other u8)

;; Data Variables
(define-data-var intervention-counter uint u0)
(define-data-var total-interventions-created uint u0)
(define-data-var total-accepted uint u0)
(define-data-var total-rejected uint u0)

;; Data Maps
(define-map interventions
  uint
  {
    patient-id: (string-ascii 64),
    pharmacist: principal,
    problem-type: uint,
    problem-description: (string-utf8 500),
    medication-involved: (string-ascii 200),
    severity-level: uint,
    status: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map prescriber-contacts
  uint
  {
    intervention-id: uint,
    prescriber-name: (string-ascii 100),
    contact-method: (string-ascii 50),
    contact-date: uint,
    response-received: bool,
    response-details: (string-utf8 500),
    contacted-by: principal
  }
)

(define-map intervention-outcomes
  uint
  {
    intervention-id: uint,
    outcome-status: uint,
    resolution-details: (string-utf8 500),
    clinical-impact: (string-utf8 300),
    cost-avoidance: uint,
    recorded-by: principal,
    recorded-at: uint
  }
)

(define-map pharmacist-registry
  principal
  {
    name: (string-ascii 100),
    license-number: (string-ascii 50),
    active: bool,
    registered-at: uint
  }
)

(define-map patient-intervention-count
  (string-ascii 64)
  uint
)

(define-map intervention-contact-count
  uint
  uint
)

;; Private Functions
(define-private (is-valid-status (status uint))
  (or 
    (is-eq status status-pending)
    (is-eq status status-prescriber-contacted)
    (is-eq status status-accepted)
    (is-eq status status-rejected)
    (is-eq status status-modified)
    (is-eq status status-monitoring)
    (is-eq status status-completed)
  )
)

(define-private (is-valid-problem-type (problem-type uint))
  (and (>= problem-type u1) (<= problem-type u8))
)

(define-private (is-pharmacist (account principal))
  (match (map-get? pharmacist-registry account)
    registry (get active registry)
    false
  )
)

;; Public Functions

;; Register a new pharmacist
(define-public (register-pharmacist (name (string-ascii 100)) (license-number (string-ascii 50)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? pharmacist-registry tx-sender)) err-already-exists)
    (ok (map-set pharmacist-registry tx-sender {
      name: name,
      license-number: license-number,
      active: true,
      registered-at: block-height
    }))
  )
)

;; Create a new intervention
(define-public (create-intervention 
  (patient-id (string-ascii 64))
  (problem-type uint)
  (problem-description (string-utf8 500))
  (medication-involved (string-ascii 200))
  (severity-level uint)
)
  (let
    (
      (intervention-id (+ (var-get intervention-counter) u1))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (is-valid-problem-type problem-type) err-invalid-input)
    (asserts! (and (>= severity-level u1) (<= severity-level u5)) err-invalid-input)
    
    (map-set interventions intervention-id {
      patient-id: patient-id,
      pharmacist: tx-sender,
      problem-type: problem-type,
      problem-description: problem-description,
      medication-involved: medication-involved,
      severity-level: severity-level,
      status: status-pending,
      created-at: block-height,
      updated-at: block-height
    })
    
    (var-set intervention-counter intervention-id)
    (var-set total-interventions-created (+ (var-get total-interventions-created) u1))
    
    ;; Update patient intervention count
    (map-set patient-intervention-count patient-id 
      (+ (default-to u0 (map-get? patient-intervention-count patient-id)) u1)
    )
    
    (ok intervention-id)
  )
)

;; Update intervention status
(define-public (update-intervention-status (intervention-id uint) (new-status uint))
  (let
    (
      (intervention (unwrap! (map-get? interventions intervention-id) err-not-found))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (map-set interventions intervention-id
      (merge intervention {
        status: new-status,
        updated-at: block-height
      })
    )
    
    ;; Update statistics
    (if (is-eq new-status status-accepted)
      (var-set total-accepted (+ (var-get total-accepted) u1))
      true
    )
    (if (is-eq new-status status-rejected)
      (var-set total-rejected (+ (var-get total-rejected) u1))
      true
    )
    
    (ok true)
  )
)

;; Document prescriber contact
(define-public (document-prescriber-contact
  (intervention-id uint)
  (prescriber-name (string-ascii 100))
  (contact-method (string-ascii 50))
  (response-received bool)
  (response-details (string-utf8 500))
)
  (let
    (
      (intervention (unwrap! (map-get? interventions intervention-id) err-not-found))
      (contact-id (+ intervention-id (* intervention-id u1000)))
      (current-count (default-to u0 (map-get? intervention-contact-count intervention-id)))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    
    (map-set prescriber-contacts contact-id {
      intervention-id: intervention-id,
      prescriber-name: prescriber-name,
      contact-method: contact-method,
      contact-date: block-height,
      response-received: response-received,
      response-details: response-details,
      contacted-by: tx-sender
    })
    
    (map-set intervention-contact-count intervention-id (+ current-count u1))
    
    ;; Update intervention status to prescriber-contacted
    (map-set interventions intervention-id
      (merge intervention {
        status: status-prescriber-contacted,
        updated-at: block-height
      })
    )
    
    (ok contact-id)
  )
)

;; Record intervention outcome
(define-public (record-outcome
  (intervention-id uint)
  (outcome-status uint)
  (resolution-details (string-utf8 500))
  (clinical-impact (string-utf8 300))
  (cost-avoidance uint)
)
  (let
    (
      (intervention (unwrap! (map-get? interventions intervention-id) err-not-found))
    )
    (asserts! (is-pharmacist tx-sender) err-unauthorized)
    (asserts! (is-valid-status outcome-status) err-invalid-status)
    
    (map-set intervention-outcomes intervention-id {
      intervention-id: intervention-id,
      outcome-status: outcome-status,
      resolution-details: resolution-details,
      clinical-impact: clinical-impact,
      cost-avoidance: cost-avoidance,
      recorded-by: tx-sender,
      recorded-at: block-height
    })
    
    ;; Update intervention status to completed
    (map-set interventions intervention-id
      (merge intervention {
        status: status-completed,
        updated-at: block-height
      })
    )
    
    (ok true)
  )
)

;; Deactivate pharmacist
(define-public (deactivate-pharmacist (pharmacist principal))
  (let
    (
      (registry (unwrap! (map-get? pharmacist-registry pharmacist) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (ok (map-set pharmacist-registry pharmacist
      (merge registry { active: false })
    ))
  )
)

;; Read-only Functions

(define-read-only (get-intervention (intervention-id uint))
  (ok (map-get? interventions intervention-id))
)

(define-read-only (get-prescriber-contact (contact-id uint))
  (ok (map-get? prescriber-contacts contact-id))
)

(define-read-only (get-intervention-outcome (intervention-id uint))
  (ok (map-get? intervention-outcomes intervention-id))
)

(define-read-only (get-pharmacist-info (pharmacist principal))
  (ok (map-get? pharmacist-registry pharmacist))
)

(define-read-only (get-patient-intervention-count (patient-id (string-ascii 64)))
  (ok (default-to u0 (map-get? patient-intervention-count patient-id)))
)

(define-read-only (get-intervention-contact-count (intervention-id uint))
  (ok (default-to u0 (map-get? intervention-contact-count intervention-id)))
)

(define-read-only (get-statistics)
  (ok {
    total-interventions: (var-get total-interventions-created),
    total-accepted: (var-get total-accepted),
    total-rejected: (var-get total-rejected),
    current-counter: (var-get intervention-counter)
  })
)

(define-read-only (get-contract-owner)
  (ok contract-owner)
)


;; title: dur-intervention-coordinator
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

