;; Property Management Contract
;; Handles property registration, ownership, and metadata management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-PROPERTY-NOT-FOUND (err u101))
(define-constant ERR-INVALID-INPUT (err u102))
(define-constant ERR-PROPERTY-EXISTS (err u103))
(define-constant ERR-INVALID-CAPACITY (err u104))
(define-constant ERR-INVALID-PRICE (err u105))

;; Data Variables
(define-data-var next-property-id uint u1)
(define-data-var total-properties uint u0)

;; Data Maps
(define-map properties
  { property-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    location: (string-ascii 200),
    capacity: uint,
    base-price: uint,
    status: (string-ascii 20),
    amenities: (list 10 (string-ascii 50)),
    created-at: uint,
    updated-at: uint
  }
)

(define-map property-owners
  { owner: principal, property-id: uint }
  { active: bool }
)

(define-map owner-property-count
  { owner: principal }
  { count: uint }
)

;; Property status constants
(define-constant STATUS-ACTIVE "active")
(define-constant STATUS-INACTIVE "inactive")
(define-constant STATUS-MAINTENANCE "maintenance")
(define-constant STATUS-SUSPENDED "suspended")

;; Read-only functions

;; Get property details by ID
(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

;; Get property owner
(define-read-only (get-property-owner (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property (ok (get owner property))
    ERR-PROPERTY-NOT-FOUND
  )
)

;; Check if property exists
(define-read-only (property-exists (property-id uint))
  (is-some (map-get? properties { property-id: property-id }))
)

;; Get properties owned by a principal
(define-read-only (get-owner-property-count (owner principal))
  (default-to u0 (get count (map-get? owner-property-count { owner: owner })))
)

;; Get total number of properties
(define-read-only (get-total-properties)
  (var-get total-properties)
)

;; Get next property ID
(define-read-only (get-next-property-id)
  (var-get next-property-id)
)

;; Check if caller owns property
(define-read-only (is-property-owner (property-id uint) (caller principal))
  (match (map-get? properties { property-id: property-id })
    property (is-eq (get owner property) caller)
    false
  )
)

;; Get property status
(define-read-only (get-property-status (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property (ok (get status property))
    ERR-PROPERTY-NOT-FOUND
  )
)

;; Check if property is available for booking
(define-read-only (is-property-available (property-id uint))
  (match (map-get? properties { property-id: property-id })
    property (is-eq (get status property) STATUS-ACTIVE)
    false
  )
)

;; Private functions

;; Validate property input data
(define-private (validate-property-data
  (name (string-ascii 100))
  (location (string-ascii 200))
  (capacity uint)
  (base-price uint))
  (and
    (> (len name) u0)
    (< (len name) u101)
    (> (len location) u0)
    (< (len location) u201)
    (> capacity u0)
    (< capacity u100)
    (> base-price u0)
  )
)

;; Update owner property count
(define-private (increment-owner-count (owner principal))
  (let ((current-count (get-owner-property-count owner)))
    (map-set owner-property-count
      { owner: owner }
      { count: (+ current-count u1) }
    )
  )
)

(define-private (decrement-owner-count (owner principal))
  (let ((current-count (get-owner-property-count owner)))
    (if (> current-count u0)
      (map-set owner-property-count
        { owner: owner }
        { count: (- current-count u1) }
      )
      true
    )
  )
)

;; Public functions

;; Register a new property
(define-public (register-property
  (name (string-ascii 100))
  (location (string-ascii 200))
  (capacity uint)
  (base-price uint)
  (amenities (list 10 (string-ascii 50))))
  (let ((property-id (var-get next-property-id))
        (caller tx-sender))
    (asserts! (validate-property-data name location capacity base-price) ERR-INVALID-INPUT)
    (asserts! (< (len amenities) u11) ERR-INVALID-INPUT)

    ;; Create property record
    (map-set properties
      { property-id: property-id }
      {
        owner: caller,
        name: name,
        location: location,
        capacity: capacity,
        base-price: base-price,
        status: STATUS-ACTIVE,
        amenities: amenities,
        created-at: block-height,
        updated-at: block-height
      }
    )

    ;; Update ownership tracking
    (map-set property-owners
      { owner: caller, property-id: property-id }
      { active: true }
    )

    ;; Update counters
    (increment-owner-count caller)
    (var-set next-property-id (+ property-id u1))
    (var-set total-properties (+ (var-get total-properties) u1))

    (ok property-id)
  )
)

;; Update property details (owner only)
(define-public (update-property
  (property-id uint)
  (name (string-ascii 100))
  (location (string-ascii 200))
  (capacity uint)
  (base-price uint)
  (amenities (list 10 (string-ascii 50))))
  (let ((caller tx-sender))
    (asserts! (property-exists property-id) ERR-PROPERTY-NOT-FOUND)
    (asserts! (is-property-owner property-id caller) ERR-NOT-AUTHORIZED)
    (asserts! (validate-property-data name location capacity base-price) ERR-INVALID-INPUT)
    (asserts! (< (len amenities) u11) ERR-INVALID-INPUT)

    (match (map-get? properties { property-id: property-id })
      property
      (begin
        (map-set properties
          { property-id: property-id }
          (merge property {
            name: name,
            location: location,
            capacity: capacity,
            base-price: base-price,
            amenities: amenities,
            updated-at: block-height
          })
        )
        (ok true)
      )
      ERR-PROPERTY-NOT-FOUND
    )
  )
)

;; Update property status (owner only)
(define-public (update-property-status (property-id uint) (new-status (string-ascii 20)))
  (let ((caller tx-sender))
    (asserts! (property-exists property-id) ERR-PROPERTY-NOT-FOUND)
    (asserts! (is-property-owner property-id caller) ERR-NOT-AUTHORIZED)
    (asserts! (or
      (is-eq new-status STATUS-ACTIVE)
      (is-eq new-status STATUS-INACTIVE)
      (is-eq new-status STATUS-MAINTENANCE)
      (is-eq new-status STATUS-SUSPENDED)
    ) ERR-INVALID-INPUT)

    (match (map-get? properties { property-id: property-id })
      property
      (begin
        (map-set properties
          { property-id: property-id }
          (merge property {
            status: new-status,
            updated-at: block-height
          })
        )
        (ok true)
      )
      ERR-PROPERTY-NOT-FOUND
    )
  )
)

;; Transfer property ownership
(define-public (transfer-property (property-id uint) (new-owner principal))
  (let ((caller tx-sender))
    (asserts! (property-exists property-id) ERR-PROPERTY-NOT-FOUND)
    (asserts! (is-property-owner property-id caller) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq caller new-owner)) ERR-INVALID-INPUT)

    (match (map-get? properties { property-id: property-id })
      property
      (begin
        ;; Update property owner
        (map-set properties
          { property-id: property-id }
          (merge property {
            owner: new-owner,
            updated-at: block-height
          })
        )

        ;; Update ownership tracking
        (map-delete property-owners { owner: caller, property-id: property-id })
        (map-set property-owners
          { owner: new-owner, property-id: property-id }
          { active: true }
        )

        ;; Update owner counts
        (decrement-owner-count caller)
        (increment-owner-count new-owner)

        (ok true)
      )
      ERR-PROPERTY-NOT-FOUND
    )
  )
)

;; Deactivate property (owner only)
(define-public (deactivate-property (property-id uint))
  (update-property-status property-id STATUS-INACTIVE)
)

;; Activate property (owner only)
(define-public (activate-property (property-id uint))
  (update-property-status property-id STATUS-ACTIVE)
)

;; Set property to maintenance mode (owner only)
(define-public (set-maintenance-mode (property-id uint))
  (update-property-status property-id STATUS-MAINTENANCE)
)
