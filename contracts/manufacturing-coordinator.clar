;; Manufacturing Coordinator Contract
;; Coordinate distributed 3D printing orders with local manufacturers,
;; optimize production schedules, verify print quality standards,
;; manage material requirements, and ensure timely order fulfillment

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-NOT-FOUND (err u101))
(define-constant ERR-INVALID-STATUS (err u102))
(define-constant ERR-INSUFFICIENT-FUNDS (err u103))
(define-constant ERR-MANUFACTURER-NOT-VERIFIED (err u104))
(define-constant ERR-ORDER-ALREADY-ASSIGNED (err u105))
(define-constant ERR-INVALID-QUALITY-SCORE (err u106))

;; Order Status Constants
(define-constant STATUS-PENDING u0)
(define-constant STATUS-ASSIGNED u1)
(define-constant STATUS-IN-PROGRESS u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-CANCELLED u4)

;; Data Maps and Variables
(define-data-var order-counter uint u0)
(define-data-var manufacturer-counter uint u0)

;; Manufacturer registration data
(define-map manufacturers
  { manufacturer-id: uint }
  {
    owner: principal,
    name: (string-ascii 64),
    location: (string-ascii 128),
    verified: bool,
    quality-score: uint,
    total-orders: uint,
    successful-orders: uint,
    active: bool
  }
)

;; Manufacturing orders data
(define-map orders
  { order-id: uint }
  {
    customer: principal,
    design-hash: (string-ascii 64),
    material-type: (string-ascii 32),
    quantity: uint,
    priority-level: uint,
    estimated-cost: uint,
    deadline: uint,
    status: uint,
    assigned-manufacturer: (optional uint),
    created-at: uint,
    updated-at: uint
  }
)

;; Order assignments tracking
(define-map order-assignments
  { order-id: uint }
  {
    manufacturer-id: uint,
    start-time: uint,
    estimated-completion: uint,
    actual-completion: (optional uint),
    quality-rating: (optional uint)
  }
)

;; Material requirements tracking
(define-map material-inventory
  { manufacturer-id: uint, material-type: (string-ascii 32) }
  {
    available-quantity: uint,
    cost-per-unit: uint,
    last-updated: uint
  }
)

;; Quality verification records
(define-map quality-verifications
  { order-id: uint }
  {
    verifier: principal,
    quality-score: uint,
    verification-time: uint,
    comments: (string-ascii 256)
  }
)

;; Private Functions

;; Calculate manufacturer ranking based on quality score and completion rate
(define-private (calculate-manufacturer-ranking (manufacturer-id uint))
  (match (map-get? manufacturers { manufacturer-id: manufacturer-id })
    manufacturer-data
    (let
      (
        (quality-score (get quality-score manufacturer-data))
        (total-orders (get total-orders manufacturer-data))
        (successful-orders (get successful-orders manufacturer-data))
        (completion-rate (if (> total-orders u0)
                           (/ (* successful-orders u100) total-orders)
                           u0))
      )
      (+ (* quality-score u60) (* completion-rate u40))
    )
    u0
  )
)

;; Find best manufacturer for an order
(define-private (find-best-manufacturer (material-type (string-ascii 32)) (quantity uint))
  (let
    (
      (manufacturer-count (var-get manufacturer-counter))
    )
    ;; For simplicity, return the first verified manufacturer
    ;; In a real implementation, this would iterate through all manufacturers
    ;; and select the best one based on location, capacity, and ranking
    (if (> manufacturer-count u0)
      (some u1)
      none
    )
  )
)

;; Public Functions

;; Register a new manufacturer
(define-public (register-manufacturer (name (string-ascii 64)) (location (string-ascii 128)))
  (let
    (
      (new-id (+ (var-get manufacturer-counter) u1))
    )
    (map-set manufacturers
      { manufacturer-id: new-id }
      {
        owner: tx-sender,
        name: name,
        location: location,
        verified: false,
        quality-score: u50,
        total-orders: u0,
        successful-orders: u0,
        active: true
      }
    )
    (var-set manufacturer-counter new-id)
    (ok new-id)
  )
)

;; Verify manufacturer (admin only)
(define-public (verify-manufacturer (manufacturer-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (match (map-get? manufacturers { manufacturer-id: manufacturer-id })
      manufacturer-data
      (begin
        (map-set manufacturers
          { manufacturer-id: manufacturer-id }
          (merge manufacturer-data { verified: true })
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Create a new printing order
(define-public (create-order 
  (design-hash (string-ascii 64))
  (material-type (string-ascii 32))
  (quantity uint)
  (priority-level uint)
  (estimated-cost uint)
  (deadline uint)
)
  (let
    (
      (new-order-id (+ (var-get order-counter) u1))
      (current-time stacks-block-height)
    )
    (map-set orders
      { order-id: new-order-id }
      {
        customer: tx-sender,
        design-hash: design-hash,
        material-type: material-type,
        quantity: quantity,
        priority-level: priority-level,
        estimated-cost: estimated-cost,
        deadline: deadline,
        status: STATUS-PENDING,
        assigned-manufacturer: none,
        created-at: current-time,
        updated-at: current-time
      }
    )
    (var-set order-counter new-order-id)
    (ok new-order-id)
  )
)

;; Assign order to manufacturer
(define-public (assign-order (order-id uint) (manufacturer-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (match (map-get? orders { order-id: order-id })
      order-data
      (match (map-get? manufacturers { manufacturer-id: manufacturer-id })
        manufacturer-data
        (begin
          (asserts! (get verified manufacturer-data) ERR-MANUFACTURER-NOT-VERIFIED)
          (asserts! (is-eq (get status order-data) STATUS-PENDING) ERR-INVALID-STATUS)
          (map-set orders
            { order-id: order-id }
            (merge order-data { 
              status: STATUS-ASSIGNED, 
              assigned-manufacturer: (some manufacturer-id),
              updated-at: stacks-block-height
            })
          )
          (map-set order-assignments
            { order-id: order-id }
            {
              manufacturer-id: manufacturer-id,
              start-time: stacks-block-height,
              estimated-completion: (+ stacks-block-height u100),
              actual-completion: none,
              quality-rating: none
            }
          )
          (ok true)
        )
        ERR-NOT-FOUND
      )
      ERR-NOT-FOUND
    )
  )
)

;; Update order status
(define-public (update-order-status (order-id uint) (new-status uint))
  (match (map-get? orders { order-id: order-id })
    order-data
    (match (get assigned-manufacturer order-data)
      assigned-manufacturer-id
      (match (map-get? manufacturers { manufacturer-id: assigned-manufacturer-id })
        manufacturer-data
        (begin
          (asserts! (is-eq tx-sender (get owner manufacturer-data)) ERR-UNAUTHORIZED)
          (map-set orders
            { order-id: order-id }
            (merge order-data { 
              status: new-status,
              updated-at: stacks-block-height
            })
          )
          (if (is-eq new-status STATUS-COMPLETED)
            (begin
              (map-set manufacturers
                { manufacturer-id: assigned-manufacturer-id }
                (merge manufacturer-data {
                  total-orders: (+ (get total-orders manufacturer-data) u1),
                  successful-orders: (+ (get successful-orders manufacturer-data) u1)
                })
              )
              (ok true)
            )
            (ok true)
          )
        )
        ERR-NOT-FOUND
      )
      ERR-UNAUTHORIZED
    )
    ERR-NOT-FOUND
  )
)

;; Submit quality verification
(define-public (submit-quality-verification 
  (order-id uint) 
  (quality-score uint) 
  (comments (string-ascii 256))
)
  (begin
    (asserts! (<= quality-score u100) ERR-INVALID-QUALITY-SCORE)
    (match (map-get? orders { order-id: order-id })
      order-data
      (begin
        (asserts! (is-eq (get status order-data) STATUS-COMPLETED) ERR-INVALID-STATUS)
        (map-set quality-verifications
          { order-id: order-id }
          {
            verifier: tx-sender,
            quality-score: quality-score,
            verification-time: stacks-block-height,
            comments: comments
          }
        )
        ;; Update manufacturer quality score
        (match (get assigned-manufacturer order-data)
          manufacturer-id
          (match (map-get? manufacturers { manufacturer-id: manufacturer-id })
            manufacturer-data
            (let
              (
                (current-score (get quality-score manufacturer-data))
                (new-score (/ (+ current-score quality-score) u2))
              )
              (map-set manufacturers
                { manufacturer-id: manufacturer-id }
                (merge manufacturer-data { quality-score: new-score })
              )
              (ok true)
            )
            ERR-NOT-FOUND
          )
          (ok true)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; Read-only functions

;; Get manufacturer details
(define-read-only (get-manufacturer (manufacturer-id uint))
  (map-get? manufacturers { manufacturer-id: manufacturer-id })
)

;; Get order details
(define-read-only (get-order (order-id uint))
  (map-get? orders { order-id: order-id })
)

;; Get order assignment details
(define-read-only (get-order-assignment (order-id uint))
  (map-get? order-assignments { order-id: order-id })
)

;; Get quality verification
(define-read-only (get-quality-verification (order-id uint))
  (map-get? quality-verifications { order-id: order-id })
)

;; Get current counters
(define-read-only (get-counters)
  {
    order-counter: (var-get order-counter),
    manufacturer-counter: (var-get manufacturer-counter)
  }
)

