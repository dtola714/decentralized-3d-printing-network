;; Design Licensing Manager Contract
;; Manage 3D design licensing and royalty distribution, protect intellectual property rights,
;; track design usage, calculate fair compensation for creators, and enable secure design sharing

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-NOT-FOUND (err u201))
(define-constant ERR-INVALID-ROYALTY-RATE (err u202))
(define-constant ERR-DESIGN-NOT-ACTIVE (err u203))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u204))
(define-constant ERR-ALREADY-EXISTS (err u205))
(define-constant ERR-INVALID-LICENSE-TYPE (err u206))
(define-constant ERR-LICENSE-EXPIRED (err u207))

;; License Type Constants
(define-constant LICENSE-COMMERCIAL u0)
(define-constant LICENSE-PERSONAL u1)
(define-constant LICENSE-EDUCATIONAL u2)
(define-constant LICENSE-OPEN-SOURCE u3)

;; Data Variables
(define-data-var design-counter uint u0)
(define-data-var license-counter uint u0)
(define-data-var total-royalties uint u0)

;; Design registry mapping
(define-map designs
  { design-id: uint }
  {
    creator: principal,
    title: (string-ascii 128),
    description: (string-ascii 512),
    ipfs-hash: (string-ascii 64),
    category: (string-ascii 32),
    royalty-rate: uint,
    base-price: uint,
    total-downloads: uint,
    total-revenue: uint,
    created-at: uint,
    active: bool,
    verification-status: bool
  }
)

;; License agreements mapping
(define-map licenses
  { license-id: uint }
  {
    design-id: uint,
    licensee: principal,
    license-type: uint,
    price-paid: uint,
    usage-limit: uint,
    usage-count: uint,
    expires-at: uint,
    created-at: uint,
    active: bool
  }
)

;; Design usage tracking
(define-map design-usage
  { design-id: uint, user: principal }
  {
    total-uses: uint,
    last-used: uint,
    total-paid: uint,
    active-license-id: (optional uint)
  }
)

;; Royalty payments tracking
(define-map royalty-payments
  { payment-id: uint }
  {
    design-id: uint,
    creator: principal,
    licensee: principal,
    amount: uint,
    payment-date: uint,
    license-id: uint
  }
)

;; Creator earnings tracking
(define-map creator-earnings
  { creator: principal }
  {
    total-designs: uint,
    total-earnings: uint,
    total-licenses: uint,
    last-payout: uint
  }
)

;; Design reviews and ratings
(define-map design-reviews
  { design-id: uint, reviewer: principal }
  {
    rating: uint,
    review-text: (string-ascii 512),
    verified-purchase: bool,
    created-at: uint
  }
)

;; Private Functions

;; Calculate licensing price based on type and design base price
(define-private (calculate-license-price (design-id uint) (license-type uint))
  (match (map-get? designs { design-id: design-id })
    design-data
    (let
      (
        (base-price (get base-price design-data))
        (multiplier (if (is-eq license-type LICENSE-COMMERCIAL)
                      u300
                      (if (is-eq license-type LICENSE-PERSONAL)
                        u100
                        (if (is-eq license-type LICENSE-EDUCATIONAL)
                          u50
                          (if (is-eq license-type LICENSE-OPEN-SOURCE)
                            u0
                            u100)))))
      )
      (/ (* base-price multiplier) u100)
    )
    u0
  )
)

;; Calculate royalty payment amount
(define-private (calculate-royalty (design-id uint) (license-price uint))
  (match (map-get? designs { design-id: design-id })
    design-data
    (let
      (
        (royalty-rate (get royalty-rate design-data))
      )
      (/ (* license-price royalty-rate) u10000) ;; royalty-rate is in basis points (1/10000)
    )
    u0
  )
)

;; Validate license type
(define-private (is-valid-license-type (license-type uint))
  (or
    (is-eq license-type LICENSE-COMMERCIAL)
    (is-eq license-type LICENSE-PERSONAL)
    (is-eq license-type LICENSE-EDUCATIONAL)
    (is-eq license-type LICENSE-OPEN-SOURCE)
  )
)

;; Public Functions

;; Register a new design
(define-public (register-design
  (title (string-ascii 128))
  (description (string-ascii 512))
  (ipfs-hash (string-ascii 64))
  (category (string-ascii 32))
  (royalty-rate uint)
  (base-price uint)
)
  (begin
    (asserts! (<= royalty-rate u10000) ERR-INVALID-ROYALTY-RATE) ;; Max 100% royalty rate
    (let
      (
        (new-design-id (+ (var-get design-counter) u1))
      )
      (map-set designs
        { design-id: new-design-id }
        {
          creator: tx-sender,
          title: title,
          description: description,
          ipfs-hash: ipfs-hash,
          category: category,
          royalty-rate: royalty-rate,
          base-price: base-price,
          total-downloads: u0,
          total-revenue: u0,
          created-at: stacks-block-height,
          active: true,
          verification-status: false
        }
      )
      (var-set design-counter new-design-id)
      ;; Update creator stats
      (match (map-get? creator-earnings { creator: tx-sender })
        existing-stats
        (map-set creator-earnings
          { creator: tx-sender }
          (merge existing-stats { total-designs: (+ (get total-designs existing-stats) u1) })
        )
        (map-set creator-earnings
          { creator: tx-sender }
          {
            total-designs: u1,
            total-earnings: u0,
            total-licenses: u0,
            last-payout: u0
          }
        )
      )
      (ok new-design-id)
    )
  )
)

;; Verify design (admin only)
(define-public (verify-design (design-id uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (match (map-get? designs { design-id: design-id })
      design-data
      (begin
        (map-set designs
          { design-id: design-id }
          (merge design-data { verification-status: true })
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Purchase a license for a design
(define-public (purchase-license 
  (design-id uint)
  (license-type uint)
  (usage-limit uint)
  (duration-blocks uint)
)
  (begin
    (asserts! (is-valid-license-type license-type) ERR-INVALID-LICENSE-TYPE)
    (match (map-get? designs { design-id: design-id })
      design-data
      (begin
        (asserts! (get active design-data) ERR-DESIGN-NOT-ACTIVE)
        (let
          (
            (license-price (calculate-license-price design-id license-type))
            (royalty-amount (calculate-royalty design-id license-price))
            (new-license-id (+ (var-get license-counter) u1))
            (expires-at (+ stacks-block-height duration-blocks))
          )
          ;; In a real implementation, this would handle STX payment
          ;; For now, we'll assume payment is made
          (map-set licenses
            { license-id: new-license-id }
            {
              design-id: design-id,
              licensee: tx-sender,
              license-type: license-type,
              price-paid: license-price,
              usage-limit: usage-limit,
              usage-count: u0,
              expires-at: expires-at,
              created-at: stacks-block-height,
              active: true
            }
          )
          (var-set license-counter new-license-id)
          ;; Update design stats
          (map-set designs
            { design-id: design-id }
            (merge design-data {
              total-downloads: (+ (get total-downloads design-data) u1),
              total-revenue: (+ (get total-revenue design-data) license-price)
            })
          )
          ;; Track usage for user
          (map-set design-usage
            { design-id: design-id, user: tx-sender }
            {
              total-uses: u0,
              last-used: stacks-block-height,
              total-paid: license-price,
              active-license-id: (some new-license-id)
            }
          )
          ;; Record royalty payment
          (map-set royalty-payments
            { payment-id: new-license-id }
            {
              design-id: design-id,
              creator: (get creator design-data),
              licensee: tx-sender,
              amount: royalty-amount,
              payment-date: stacks-block-height,
              license-id: new-license-id
            }
          )
          ;; Update creator earnings
          (match (map-get? creator-earnings { creator: (get creator design-data) })
            creator-stats
            (map-set creator-earnings
              { creator: (get creator design-data) }
              (merge creator-stats {
                total-earnings: (+ (get total-earnings creator-stats) royalty-amount),
                total-licenses: (+ (get total-licenses creator-stats) u1)
              })
            )
            (map-set creator-earnings
              { creator: (get creator design-data) }
              {
                total-designs: u0,
                total-earnings: royalty-amount,
                total-licenses: u1,
                last-payout: stacks-block-height
              }
            )
          )
          (var-set total-royalties (+ (var-get total-royalties) royalty-amount))
          (ok new-license-id)
        )
      )
      ERR-NOT-FOUND
    )
  )
)

;; Record design usage
(define-public (record-usage (design-id uint) (license-id uint))
  (match (map-get? licenses { license-id: license-id })
    license-data
    (begin
      (asserts! (is-eq tx-sender (get licensee license-data)) ERR-UNAUTHORIZED)
      (asserts! (is-eq design-id (get design-id license-data)) ERR-NOT-FOUND)
      (asserts! (get active license-data) ERR-DESIGN-NOT-ACTIVE)
      (asserts! (< stacks-block-height (get expires-at license-data)) ERR-LICENSE-EXPIRED)
      (asserts! (< (get usage-count license-data) (get usage-limit license-data)) ERR-INSUFFICIENT-PAYMENT)
      ;; Update license usage count
      (map-set licenses
        { license-id: license-id }
        (merge license-data {
          usage-count: (+ (get usage-count license-data) u1)
        })
      )
      ;; Update user's design usage tracking
      (match (map-get? design-usage { design-id: design-id, user: tx-sender })
        usage-data
        (map-set design-usage
          { design-id: design-id, user: tx-sender }
          (merge usage-data {
            total-uses: (+ (get total-uses usage-data) u1),
            last-used: stacks-block-height
          })
        )
        (map-set design-usage
          { design-id: design-id, user: tx-sender }
          {
            total-uses: u1,
            last-used: stacks-block-height,
            total-paid: u0,
            active-license-id: (some license-id)
          }
        )
      )
      (ok true)
    )
    ERR-NOT-FOUND
  )
)

;; Submit design review
(define-public (submit-review 
  (design-id uint)
  (rating uint)
  (review-text (string-ascii 512))
)
  (begin
    (asserts! (<= rating u5) ERR-INVALID-ROYALTY-RATE) ;; Max 5 star rating
    (match (map-get? designs { design-id: design-id })
      design-data
      (let
        (
          (has-license (is-some (map-get? design-usage { design-id: design-id, user: tx-sender })))
        )
        (map-set design-reviews
          { design-id: design-id, reviewer: tx-sender }
          {
            rating: rating,
            review-text: review-text,
            verified-purchase: has-license,
            created-at: stacks-block-height
          }
        )
        (ok true)
      )
      ERR-NOT-FOUND
    )
  )
)

;; Update design information (creator only)
(define-public (update-design
  (design-id uint)
  (title (string-ascii 128))
  (description (string-ascii 512))
  (royalty-rate uint)
  (base-price uint)
)
  (match (map-get? designs { design-id: design-id })
    design-data
    (begin
      (asserts! (is-eq tx-sender (get creator design-data)) ERR-UNAUTHORIZED)
      (asserts! (<= royalty-rate u10000) ERR-INVALID-ROYALTY-RATE)
      (map-set designs
        { design-id: design-id }
        (merge design-data {
          title: title,
          description: description,
          royalty-rate: royalty-rate,
          base-price: base-price
        })
      )
      (ok true)
    )
    ERR-NOT-FOUND
  )
)

;; Deactivate design (creator only)
(define-public (deactivate-design (design-id uint))
  (match (map-get? designs { design-id: design-id })
    design-data
    (begin
      (asserts! (is-eq tx-sender (get creator design-data)) ERR-UNAUTHORIZED)
      (map-set designs
        { design-id: design-id }
        (merge design-data { active: false })
      )
      (ok true)
    )
    ERR-NOT-FOUND
  )
)

;; Read-only Functions

;; Get design details
(define-read-only (get-design (design-id uint))
  (map-get? designs { design-id: design-id })
)

;; Get license details
(define-read-only (get-license (license-id uint))
  (map-get? licenses { license-id: license-id })
)

;; Get design usage stats
(define-read-only (get-design-usage (design-id uint) (user principal))
  (map-get? design-usage { design-id: design-id, user: user })
)

;; Get creator earnings
(define-read-only (get-creator-earnings (creator principal))
  (map-get? creator-earnings { creator: creator })
)

;; Get design review
(define-read-only (get-design-review (design-id uint) (reviewer principal))
  (map-get? design-reviews { design-id: design-id, reviewer: reviewer })
)

;; Get license price for a design
(define-read-only (get-license-price (design-id uint) (license-type uint))
  (calculate-license-price design-id license-type)
)

;; Get current counters and totals
(define-read-only (get-platform-stats)
  {
    total-designs: (var-get design-counter),
    total-licenses: (var-get license-counter),
    total-royalties: (var-get total-royalties)
  }
)

