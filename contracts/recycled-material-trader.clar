;; Recycled Material Trader Contract
;; Marketplace for recycled materials with quality verification and environmental tracking

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-LISTING-NOT-FOUND (err u101))
(define-constant ERR-ORDER-NOT-FOUND (err u102))
(define-constant ERR-INVALID-AMOUNT (err u103))
(define-constant ERR-INVALID-PRICE (err u104))
(define-constant ERR-INSUFFICIENT-QUANTITY (err u105))
(define-constant ERR-ORDER-ALREADY-FILLED (err u106))
(define-constant ERR-INVALID-STATUS (err u107))
(define-constant ERR-QUALITY-NOT-VERIFIED (err u108))
(define-constant ERR-DISPUTE-EXISTS (err u109))

;; Material Type Constants
(define-constant MATERIAL-PLASTIC u1)
(define-constant MATERIAL-METAL u2)
(define-constant MATERIAL-PAPER u3)
(define-constant MATERIAL-GLASS u4)
(define-constant MATERIAL-ELECTRONICS u5)

;; Order Status
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-PENDING u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-CANCELLED u4)
(define-constant STATUS-DISPUTED u5)

;; Data Variables
(define-data-var listing-nonce uint u0)
(define-data-var order-nonce uint u0)
(define-data-var quality-cert-nonce uint u0)
(define-data-var total-materials-traded uint u0)
(define-data-var total-co2-saved uint u0)
(define-data-var total-waste-diverted uint u0)

;; Data Maps
(define-map material-listings
    uint
    {
        seller: principal,
        material-type: uint,
        material-name: (string-ascii 100),
        description: (string-utf8 300),
        quantity: uint, ;; in kg
        price-per-kg: uint,
        quality-score: uint, ;; 0-100
        location: (string-ascii 100),
        is-active: bool,
        listed-block: uint,
        quality-certified: bool,
        total-sold: uint
    }
)

(define-map orders
    uint
    {
        listing-id: uint,
        buyer: principal,
        seller: principal,
        quantity: uint,
        total-price: uint,
        status: uint,
        order-block: uint,
        completion-block: uint,
        delivery-confirmed: bool,
        co2-impact: uint,
        waste-impact: uint
    }
)

(define-map quality-certificates
    uint
    {
        listing-id: uint,
        issuer: principal,
        purity-percentage: uint,
        contamination-level: uint,
        test-date-block: uint,
        certification-hash: (buff 32),
        is-valid: bool
    }
)

(define-map seller-listings
    principal
    (list 100 uint)
)

(define-map buyer-orders
    principal
    (list 50 uint)
)

(define-map listing-orders
    uint
    (list 50 uint)
)

(define-map environmental-impact
    principal
    {
        total-co2-saved: uint,
        total-waste-diverted: uint,
        transactions-count: uint
    }
)

;; Private Functions
(define-private (is-listing-owner (listing-id uint) (user principal))
    (match (map-get? material-listings listing-id)
        listing (is-eq (get seller listing) user)
        false
    )
)

(define-private (calculate-co2-savings (material-type uint) (quantity uint))
    ;; Simplified calculation: different materials save different CO2 amounts
    (if (is-eq material-type MATERIAL-PLASTIC)
        (* quantity u2) ;; 2kg CO2 per kg plastic recycled
        (if (is-eq material-type MATERIAL-METAL)
            (* quantity u5) ;; 5kg CO2 per kg metal recycled
            (if (is-eq material-type MATERIAL-PAPER)
                (* quantity u1) ;; 1kg CO2 per kg paper recycled
                (* quantity u3) ;; default 3kg
            )
        )
    )
)

;; Read-only Functions
(define-read-only (get-listing (listing-id uint))
    (ok (map-get? material-listings listing-id))
)

(define-read-only (get-order (order-id uint))
    (ok (map-get? orders order-id))
)

(define-read-only (get-quality-certificate (cert-id uint))
    (ok (map-get? quality-certificates cert-id))
)

(define-read-only (get-seller-listings (seller principal))
    (ok (default-to (list) (map-get? seller-listings seller)))
)

(define-read-only (get-buyer-orders (buyer principal))
    (ok (default-to (list) (map-get? buyer-orders buyer)))
)

(define-read-only (get-listing-orders (listing-id uint))
    (ok (default-to (list) (map-get? listing-orders listing-id)))
)

(define-read-only (get-environmental-impact (user principal))
    (ok (default-to 
        {total-co2-saved: u0, total-waste-diverted: u0, transactions-count: u0}
        (map-get? environmental-impact user)
    ))
)

(define-read-only (get-marketplace-stats)
    (ok {
        total-listings: (var-get listing-nonce),
        total-orders: (var-get order-nonce),
        total-materials-traded: (var-get total-materials-traded),
        total-co2-saved: (var-get total-co2-saved),
        total-waste-diverted: (var-get total-waste-diverted)
    })
)

;; Public Functions
(define-public (list-material
    (material-type uint)
    (material-name (string-ascii 100))
    (description (string-utf8 300))
    (quantity uint)
    (price-per-kg uint)
    (quality-score uint)
    (location (string-ascii 100))
)
    (let
        (
            (listing-id (var-get listing-nonce))
        )
        (asserts! (> quantity u0) ERR-INVALID-AMOUNT)
        (asserts! (> price-per-kg u0) ERR-INVALID-PRICE)
        (asserts! (<= quality-score u100) ERR-INVALID-AMOUNT)
        
        (map-set material-listings listing-id {
            seller: tx-sender,
            material-type: material-type,
            material-name: material-name,
            description: description,
            quantity: quantity,
            price-per-kg: price-per-kg,
            quality-score: quality-score,
            location: location,
            is-active: true,
            listed-block: stacks-block-height,
            quality-certified: false,
            total-sold: u0
        })
        
        (map-set seller-listings tx-sender
            (unwrap-panic (as-max-len?
                (append (default-to (list) (map-get? seller-listings tx-sender)) listing-id)
                u100
            ))
        )
        
        (var-set listing-nonce (+ listing-id u1))
        (ok listing-id)
    )
)

(define-public (issue-quality-certificate
    (listing-id uint)
    (purity-percentage uint)
    (contamination-level uint)
    (certification-hash (buff 32))
)
    (let
        (
            (listing (unwrap! (map-get? material-listings listing-id) ERR-LISTING-NOT-FOUND))
            (cert-id (var-get quality-cert-nonce))
        )
        (asserts! (or (is-eq tx-sender CONTRACT-OWNER) (is-eq tx-sender (get seller listing))) ERR-NOT-AUTHORIZED)
        (asserts! (<= purity-percentage u100) ERR-INVALID-AMOUNT)
        (asserts! (<= contamination-level u100) ERR-INVALID-AMOUNT)
        
        (map-set quality-certificates cert-id {
            listing-id: listing-id,
            issuer: tx-sender,
            purity-percentage: purity-percentage,
            contamination-level: contamination-level,
            test-date-block: stacks-block-height,
            certification-hash: certification-hash,
            is-valid: true
        })
        
        (map-set material-listings listing-id (merge listing {
            quality-certified: true
        }))
        
        (var-set quality-cert-nonce (+ cert-id u1))
        (ok cert-id)
    )
)

(define-public (create-order
    (listing-id uint)
    (quantity uint)
)
    (let
        (
            (listing (unwrap! (map-get? material-listings listing-id) ERR-LISTING-NOT-FOUND))
            (order-id (var-get order-nonce))
            (total-price (* quantity (get price-per-kg listing)))
            (co2-saved (calculate-co2-savings (get material-type listing) quantity))
        )
        (asserts! (get is-active listing) ERR-INVALID-STATUS)
        (asserts! (>= (get quantity listing) quantity) ERR-INSUFFICIENT-QUANTITY)
        (asserts! (> quantity u0) ERR-INVALID-AMOUNT)
        
        (map-set orders order-id {
            listing-id: listing-id,
            buyer: tx-sender,
            seller: (get seller listing),
            quantity: quantity,
            total-price: total-price,
            status: STATUS-PENDING,
            order-block: stacks-block-height,
            completion-block: u0,
            delivery-confirmed: false,
            co2-impact: co2-saved,
            waste-impact: quantity
        })
        
        (map-set buyer-orders tx-sender
            (unwrap-panic (as-max-len?
                (append (default-to (list) (map-get? buyer-orders tx-sender)) order-id)
                u50
            ))
        )
        
        (map-set listing-orders listing-id
            (unwrap-panic (as-max-len?
                (append (default-to (list) (map-get? listing-orders listing-id)) order-id)
                u50
            ))
        )
        
        ;; Update listing quantity
        (map-set material-listings listing-id (merge listing {
            quantity: (- (get quantity listing) quantity),
            total-sold: (+ (get total-sold listing) quantity)
        }))
        
        (var-set order-nonce (+ order-id u1))
        (ok order-id)
    )
)

(define-public (confirm-delivery (order-id uint))
    (let
        (
            (order (unwrap! (map-get? orders order-id) ERR-ORDER-NOT-FOUND))
            (buyer-impact (default-to 
                {total-co2-saved: u0, total-waste-diverted: u0, transactions-count: u0}
                (map-get? environmental-impact (get buyer order))
            ))
            (seller-impact (default-to 
                {total-co2-saved: u0, total-waste-diverted: u0, transactions-count: u0}
                (map-get? environmental-impact (get seller order))
            ))
        )
        (asserts! (is-eq tx-sender (get buyer order)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-PENDING) ERR-INVALID-STATUS)
        
        (map-set orders order-id (merge order {
            status: STATUS-COMPLETED,
            completion-block: stacks-block-height,
            delivery-confirmed: true
        }))
        
        ;; Update environmental impact for both parties
        (map-set environmental-impact (get buyer order) {
            total-co2-saved: (+ (get total-co2-saved buyer-impact) (get co2-impact order)),
            total-waste-diverted: (+ (get total-waste-diverted buyer-impact) (get waste-impact order)),
            transactions-count: (+ (get transactions-count buyer-impact) u1)
        })
        
        (map-set environmental-impact (get seller order) {
            total-co2-saved: (+ (get total-co2-saved seller-impact) (get co2-impact order)),
            total-waste-diverted: (+ (get total-waste-diverted seller-impact) (get waste-impact order)),
            transactions-count: (+ (get transactions-count seller-impact) u1)
        })
        
        ;; Update global stats
        (var-set total-materials-traded (+ (var-get total-materials-traded) (get quantity order)))
        (var-set total-co2-saved (+ (var-get total-co2-saved) (get co2-impact order)))
        (var-set total-waste-diverted (+ (var-get total-waste-diverted) (get waste-impact order)))
        
        (ok true)
    )
)

(define-public (cancel-order (order-id uint))
    (let
        (
            (order (unwrap! (map-get? orders order-id) ERR-ORDER-NOT-FOUND))
            (listing (unwrap! (map-get? material-listings (get listing-id order)) ERR-LISTING-NOT-FOUND))
        )
        (asserts! (or 
            (is-eq tx-sender (get buyer order))
            (is-eq tx-sender (get seller order))
        ) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-PENDING) ERR-INVALID-STATUS)
        
        (map-set orders order-id (merge order {
            status: STATUS-CANCELLED
        }))
        
        ;; Restore quantity to listing
        (map-set material-listings (get listing-id order) (merge listing {
            quantity: (+ (get quantity listing) (get quantity order)),
            total-sold: (- (get total-sold listing) (get quantity order))
        }))
        
        (ok true)
    )
)

(define-public (update-listing-price (listing-id uint) (new-price uint))
    (let
        (
            (listing (unwrap! (map-get? material-listings listing-id) ERR-LISTING-NOT-FOUND))
        )
        (asserts! (is-listing-owner listing-id tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (> new-price u0) ERR-INVALID-PRICE)
        
        (map-set material-listings listing-id (merge listing {
            price-per-kg: new-price
        }))
        
        (ok true)
    )
)

(define-public (deactivate-listing (listing-id uint))
    (let
        (
            (listing (unwrap! (map-get? material-listings listing-id) ERR-LISTING-NOT-FOUND))
        )
        (asserts! (is-listing-owner listing-id tx-sender) ERR-NOT-AUTHORIZED)
        
        (map-set material-listings listing-id (merge listing {
            is-active: false
        }))
        
        (ok true)
    )
)

(define-public (raise-dispute (order-id uint))
    (let
        (
            (order (unwrap! (map-get? orders order-id) ERR-ORDER-NOT-FOUND))
        )
        (asserts! (or 
            (is-eq tx-sender (get buyer order))
            (is-eq tx-sender (get seller order))
        ) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-PENDING) ERR-INVALID-STATUS)
        
        (map-set orders order-id (merge order {
            status: STATUS-DISPUTED
        }))
        
        (ok true)
    )
)

(define-public (resolve-dispute (order-id uint) (resolution uint))
    (let
        (
            (order (unwrap! (map-get? orders order-id) ERR-ORDER-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status order) STATUS-DISPUTED) ERR-INVALID-STATUS)
        
        (map-set orders order-id (merge order {
            status: resolution
        }))
        
        (ok true)
    )
)

;; title: recycled-material-trader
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

