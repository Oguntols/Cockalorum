;; Cockalorum - Laboratory Equipment Sharing Network
;; A decentralized platform for research equipment rental with stake-based reputation,
;; usage-based dynamic pricing, calibration verification, and research grant integration

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-EQUIPMENT-NOT-FOUND (err u101))
(define-constant ERR-EQUIPMENT-UNAVAILABLE (err u102))
(define-constant ERR-INSUFFICIENT-STAKE (err u103))
(define-constant ERR-INVALID-RENTAL (err u104))
(define-constant ERR-RENTAL-ACTIVE (err u105))
(define-constant ERR-RENTAL-NOT-FOUND (err u106))
(define-constant ERR-INVALID-PARAMETERS (err u107))
(define-constant ERR-CALIBRATION-EXPIRED (err u108))
(define-constant ERR-INSUFFICIENT-FUNDS (err u109))
(define-constant ERR-DISPUTE-EXISTS (err u110))
(define-constant ERR-INVALID-RATING (err u111))
(define-constant ERR-GRANT-NOT-FOUND (err u112))
(define-constant ERR-EQUIPMENT-DAMAGED (err u113))

;; Minimum stake requirements
(define-constant MIN-PROVIDER-STAKE u1000000) ;; 1 STX in microSTX
(define-constant MIN-RENTER-STAKE u100000)    ;; 0.1 STX in microSTX

;; Fee structure (basis points, 10000 = 100%)
(define-constant PLATFORM-FEE-BPS u250)        ;; 2.5%
(define-constant INSURANCE-POOL-BPS u100)      ;; 1%
(define-constant LATE-FEE-MULTIPLIER u150)     ;; 1.5x per day late

;; Calibration validity period (blocks, ~1 month)
(define-constant CALIBRATION-VALIDITY u4320)

;; Data Variables
(define-data-var equipment-nonce uint u0)
(define-data-var rental-nonce uint u0)
(define-data-var grant-nonce uint u0)
(define-data-var total-platform-fees uint u0)
(define-data-var insurance-pool-balance uint u0)
(define-data-var protocol-paused bool false)

;; Equipment categories with base multipliers
(define-map equipment-categories
    { category: (string-ascii 50) }
    {
        base-multiplier: uint,
        min-calibration-interval: uint,
        insurance-multiplier: uint
    }
)

;; Equipment registry
(define-map equipment
    { equipment-id: uint }
    {
        owner: principal,
        name: (string-utf8 256),
        category: (string-ascii 50),
        description: (string-utf8 1024),
        specifications: (string-utf8 512),
        base-price-per-hour: uint,
        location-hash: (buff 32),
        available: bool,
        total-rentals: uint,
        total-revenue: uint,
        average-rating: uint,
        rating-count: uint,
        last-calibration-block: uint,
        calibration-certificate-hash: (buff 32),
        damage-deposit: uint,
        created-at: uint
    }
)

;; Provider reputation and stakes
(define-map providers
    { provider: principal }
    {
        stake-amount: uint,
        equipment-count: uint,
        total-rentals: uint,
        total-revenue: uint,
        reputation-score: uint,
        dispute-count: uint,
        resolution-rate: uint,
        active-since: uint,
        verified: bool
    }
)

;; Renter profiles and history
(define-map renters
    { renter: principal }
    {
        stake-amount: uint,
        total-rentals: uint,
        total-spent: uint,
        reputation-score: uint,
        late-returns: uint,
        damage-incidents: uint,
        average-rating: uint,
        grant-eligible: bool
    }
)

;; Active rentals
(define-map rentals
    { rental-id: uint }
    {
        equipment-id: uint,
        renter: principal,
        provider: principal,
        start-block: uint,
        end-block: uint,
        hourly-rate: uint,
        total-cost: uint,
        deposit-held: uint,
        returned: bool,
        return-block: uint,
        condition-rating: uint,
        renter-rating: uint,
        late-fee: uint,
        grant-subsidized: bool,
        grant-id: (optional uint)
    }
)

;; Research grant pool for subsidized equipment access
(define-map research-grants
    { grant-id: uint }
    {
        name: (string-utf8 256),
        funding-amount: uint,
        remaining-funds: uint,
        eligible-categories: (list 10 (string-ascii 50)),
        max-subsidy-percentage: uint,
        admin: principal,
        active: bool,
        beneficiary-count: uint,
        created-at: uint
    }
)

;; Grant beneficiary tracking
(define-map grant-beneficiaries
    { grant-id: uint, beneficiary: principal }
    {
        total-subsidy: uint,
        rental-count: uint,
        approved: bool
    }
)

;; Dispute resolution system
(define-map disputes
    { rental-id: uint }
    {
        initiated-by: principal,
        dispute-type: (string-ascii 50),
        description: (string-utf8 512),
        evidence-hash: (buff 32),
        status: (string-ascii 20),
        resolution: (optional (string-utf8 512)),
        resolved-at: (optional uint),
        arbitrator: (optional principal)
    }
)

;; Dynamic pricing based on utilization
(define-map equipment-utilization
    { equipment-id: uint, period: uint }
    {
        total-hours-rented: uint,
        total-hours-available: uint,
        utilization-rate: uint,
        price-adjustment: uint
    }
)

;; Calibration service providers
(define-map calibration-providers
    { provider: principal }
    {
        certified: bool,
        service-count: uint,
        rating: uint,
        specializations: (list 10 (string-ascii 50))
    }
)

;; Read-only functions

(define-read-only (get-equipment (equipment-id uint))
    (map-get? equipment { equipment-id: equipment-id })
)

(define-read-only (get-provider (provider principal))
    (map-get? providers { provider: provider })
)

(define-read-only (get-renter (renter principal))
    (map-get? renters { renter: renter })
)

(define-read-only (get-rental (rental-id uint))
    (map-get? rentals { rental-id: rental-id })
)

(define-read-only (get-research-grant (grant-id uint))
    (map-get? research-grants { grant-id: grant-id })
)

(define-read-only (get-dispute (rental-id uint))
    (map-get? disputes { rental-id: rental-id })
)

(define-read-only (get-equipment-category (category (string-ascii 50)))
    (map-get? equipment-categories { category: category })
)

(define-read-only (calculate-rental-cost (equipment-id uint) (duration-hours uint))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) ERR-EQUIPMENT-NOT-FOUND))
            (base-price (get base-price-per-hour equipment-data))
            (current-period (/ stacks-block-height u4320))
            (utilization-data (default-to 
                { total-hours-rented: u0, total-hours-available: u1, utilization-rate: u0, price-adjustment: u10000 }
                (map-get? equipment-utilization { equipment-id: equipment-id, period: current-period })
            ))
            (price-adjustment (get price-adjustment utilization-data))
            (adjusted-price (/ (* base-price price-adjustment) u10000))
            (subtotal (* adjusted-price duration-hours))
            (platform-fee (/ (* subtotal PLATFORM-FEE-BPS) u10000))
            (insurance-fee (/ (* subtotal INSURANCE-POOL-BPS) u10000))
            (total (+ subtotal (+ platform-fee insurance-fee)))
        )
        (ok {
            base-cost: subtotal,
            platform-fee: platform-fee,
            insurance-fee: insurance-fee,
            total-cost: total,
            hourly-rate: adjusted-price
        })
    )
)

(define-read-only (check-calibration-status (equipment-id uint))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) ERR-EQUIPMENT-NOT-FOUND))
            (last-calibration (get last-calibration-block equipment-data))
            (blocks-since-calibration (- stacks-block-height last-calibration))
            (valid (< blocks-since-calibration CALIBRATION-VALIDITY))
        )
        (ok {
            valid: valid,
            blocks-remaining: (if valid (- CALIBRATION-VALIDITY blocks-since-calibration) u0),
            last-calibration-block: last-calibration
        })
    )
)

(define-read-only (get-platform-stats)
    (ok {
        total-equipment: (var-get equipment-nonce),
        total-rentals: (var-get rental-nonce),
        total-platform-fees: (var-get total-platform-fees),
        insurance-pool-balance: (var-get insurance-pool-balance),
        protocol-paused: (var-get protocol-paused)
    })
)

(define-read-only (calculate-reputation-score (total-rentals uint) (positive-ratings uint) (dispute-count uint))
    (let
        (
            (base-score u1000)
            (rental-bonus (/ (* total-rentals u10) u1))
            (rating-percentage (if (> total-rentals u0) (/ (* positive-ratings u100) total-rentals) u0))
            (rating-bonus (/ (* rating-percentage u5) u1))
            (dispute-penalty (* dispute-count u50))
            (raw-score (+ base-score (+ rental-bonus rating-bonus)))
            (final-score (if (> raw-score dispute-penalty) (- raw-score dispute-penalty) u0))
        )
        (ok final-score)
    )
)

;; Private utility functions

(define-private (min-uint (a uint) (b uint))
    (if (<= a b) a b)
)

(define-private (max-uint (a uint) (b uint))
    (if (>= a b) a b)
)

;; Administrative functions

(define-public (initialize-categories)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        
        ;; Microscopy equipment
        (map-set equipment-categories
            { category: "microscopy" }
            { base-multiplier: u10000, min-calibration-interval: u2160, insurance-multiplier: u15000 }
        )
        
        ;; Spectroscopy equipment
        (map-set equipment-categories
            { category: "spectroscopy" }
            { base-multiplier: u12000, min-calibration-interval: u2160, insurance-multiplier: u18000 }
        )
        
        ;; Centrifuges and separation
        (map-set equipment-categories
            { category: "centrifuge" }
            { base-multiplier: u8000, min-calibration-interval: u4320, insurance-multiplier: u12000 }
        )
        
        ;; PCR and thermal cyclers
        (map-set equipment-categories
            { category: "pcr" }
            { base-multiplier: u11000, min-calibration-interval: u2160, insurance-multiplier: u16000 }
        )
        
        ;; Chromatography systems
        (map-set equipment-categories
            { category: "chromatography" }
            { base-multiplier: u13000, min-calibration-interval: u2160, insurance-multiplier: u20000 }
        )
        
        (ok true)
    )
)

(define-public (toggle-protocol-pause)
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (var-set protocol-paused (not (var-get protocol-paused)))
        (ok (var-get protocol-paused))
    )
)

;; Provider functions

(define-public (register-as-provider (stake-amount uint))
    (let
        (
            (existing-provider (map-get? providers { provider: tx-sender }))
        )
        (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (>= stake-amount MIN-PROVIDER-STAKE) ERR-INSUFFICIENT-STAKE)
        (asserts! (is-none existing-provider) ERR-INVALID-PARAMETERS)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Register provider
        (map-set providers
            { provider: tx-sender }
            {
                stake-amount: stake-amount,
                equipment-count: u0,
                total-rentals: u0,
                total-revenue: u0,
                reputation-score: u1000,
                dispute-count: u0,
                resolution-rate: u100,
                active-since: stacks-block-height,
                verified: false
            }
        )
        
        (ok true)
    )
)

(define-public (list-equipment 
    (name (string-utf8 256))
    (category (string-ascii 50))
    (description (string-utf8 1024))
    (specifications (string-utf8 512))
    (base-price-per-hour uint)
    (location-hash (buff 32))
    (damage-deposit uint)
    (calibration-certificate-hash (buff 32)))
    (let
        (
            (equipment-id (+ (var-get equipment-nonce) u1))
            (provider-data (unwrap! (get-provider tx-sender) ERR-NOT-AUTHORIZED))
            (category-data (unwrap! (get-equipment-category category) ERR-INVALID-PARAMETERS))
        )
        (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (> base-price-per-hour u0) ERR-INVALID-PARAMETERS)
        (asserts! (> damage-deposit u0) ERR-INVALID-PARAMETERS)
        
        ;; Create equipment listing
        (map-set equipment
            { equipment-id: equipment-id }
            {
                owner: tx-sender,
                name: name,
                category: category,
                description: description,
                specifications: specifications,
                base-price-per-hour: base-price-per-hour,
                location-hash: location-hash,
                available: true,
                total-rentals: u0,
                total-revenue: u0,
                average-rating: u0,
                rating-count: u0,
                last-calibration-block: stacks-block-height,
                calibration-certificate-hash: calibration-certificate-hash,
                damage-deposit: damage-deposit,
                created-at: stacks-block-height
            }
        )
        
        ;; Update provider stats
        (map-set providers
            { provider: tx-sender }
            (merge provider-data { equipment-count: (+ (get equipment-count provider-data) u1) })
        )
        
        (var-set equipment-nonce equipment-id)
        (ok equipment-id)
    )
)

(define-public (update-equipment-availability (equipment-id uint) (available bool))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) ERR-EQUIPMENT-NOT-FOUND))
        )
        (asserts! (is-eq (get owner equipment-data) tx-sender) ERR-NOT-AUTHORIZED)
        
        (map-set equipment
            { equipment-id: equipment-id }
            (merge equipment-data { available: available })
        )
        
        (ok true)
    )
)

(define-public (update-calibration 
    (equipment-id uint)
    (calibration-certificate-hash (buff 32)))
    (let
        (
            (equipment-data (unwrap! (get-equipment equipment-id) ERR-EQUIPMENT-NOT-FOUND))
        )
        (asserts! (is-eq (get owner equipment-data) tx-sender) ERR-NOT-AUTHORIZED)
        
        (map-set equipment
            { equipment-id: equipment-id }
            (merge equipment-data {
                last-calibration-block: stacks-block-height,
                calibration-certificate-hash: calibration-certificate-hash
            })
        )
        
        (ok true)
    )
)

;; Renter functions

(define-public (register-as-renter (stake-amount uint))
    (let
        (
            (existing-renter (map-get? renters { renter: tx-sender }))
        )
        (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (>= stake-amount MIN-RENTER-STAKE) ERR-INSUFFICIENT-STAKE)
        (asserts! (is-none existing-renter) ERR-INVALID-PARAMETERS)
        
        ;; Transfer stake to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))
        
        ;; Register renter
        (map-set renters
            { renter: tx-sender }
            {
                stake-amount: stake-amount,
                total-rentals: u0,
                total-spent: u0,
                reputation-score: u1000,
                late-returns: u0,
                damage-incidents: u0,
                average-rating: u0,
                grant-eligible: false
            }
        )
        
        (ok true)
    )
)

(define-public (create-rental 
    (equipment-id uint)
    (duration-hours uint)
    (grant-id (optional uint)))
    (let
        (
            (rental-id (+ (var-get rental-nonce) u1))
            (equipment-data (unwrap! (get-equipment equipment-id) ERR-EQUIPMENT-NOT-FOUND))
            (renter-data (unwrap! (get-renter tx-sender) ERR-NOT-AUTHORIZED))
            (provider-data (unwrap! (get-provider (get owner equipment-data)) ERR-NOT-AUTHORIZED))
            (cost-calc (unwrap! (calculate-rental-cost equipment-id duration-hours) ERR-INVALID-PARAMETERS))
            (total-cost (get total-cost cost-calc))
            (damage-deposit (get damage-deposit equipment-data))
            (total-payment (+ total-cost damage-deposit))
            (calibration-check (unwrap! (check-calibration-status equipment-id) ERR-INVALID-PARAMETERS))
        )
        (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (get available equipment-data) ERR-EQUIPMENT-UNAVAILABLE)
        (asserts! (get valid calibration-check) ERR-CALIBRATION-EXPIRED)
        (asserts! (> duration-hours u0) ERR-INVALID-PARAMETERS)
        
        ;; Calculate final cost with grant subsidy if applicable
        (let
            (
                (subsidized-result (if (is-some grant-id)
                    (apply-grant-subsidy total-cost (unwrap-panic grant-id) equipment-data)
                    (ok total-cost)
                ))
                (final-cost (unwrap! subsidized-result ERR-GRANT-NOT-FOUND))
                (final-payment (+ final-cost damage-deposit))
            )
            
            ;; Transfer payment to contract
            (try! (stx-transfer? final-payment tx-sender (as-contract tx-sender)))
            
            ;; Create rental record
            (map-set rentals
                { rental-id: rental-id }
                {
                    equipment-id: equipment-id,
                    renter: tx-sender,
                    provider: (get owner equipment-data),
                    start-block: stacks-block-height,
                    end-block: (+ stacks-block-height (* duration-hours u6)),
                    hourly-rate: (get hourly-rate cost-calc),
                    total-cost: final-cost,
                    deposit-held: damage-deposit,
                    returned: false,
                    return-block: u0,
                    condition-rating: u0,
                    renter-rating: u0,
                    late-fee: u0,
                    grant-subsidized: (is-some grant-id),
                    grant-id: grant-id
                }
            )
            
            ;; Update equipment availability
            (map-set equipment
                { equipment-id: equipment-id }
                (merge equipment-data { available: false })
            )
            
            ;; Update renter stats
            (map-set renters
                { renter: tx-sender }
                (merge renter-data {
                    total-rentals: (+ (get total-rentals renter-data) u1),
                    total-spent: (+ (get total-spent renter-data) final-cost)
                })
            )
            
            (var-set rental-nonce rental-id)
            (ok rental-id)
        )
    )
)

(define-public (return-equipment 
    (rental-id uint)
    (condition-rating uint))
    (let
        (
            (rental-data (unwrap! (get-rental rental-id) ERR-RENTAL-NOT-FOUND))
            (equipment-data (unwrap! (get-equipment (get equipment-id rental-data)) ERR-EQUIPMENT-NOT-FOUND))
            (provider-data (unwrap! (get-provider (get provider rental-data)) ERR-NOT-AUTHORIZED))
            (renter-data (unwrap! (get-renter tx-sender) ERR-NOT-AUTHORIZED))
        )
        (asserts! (is-eq (get renter rental-data) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (get returned rental-data)) ERR-INVALID-RENTAL)
        (asserts! (and (>= condition-rating u1) (<= condition-rating u5)) ERR-INVALID-RATING)
        
        (let
            (
                (is-late (> stacks-block-height (get end-block rental-data)))
                (blocks-late (if is-late (- stacks-block-height (get end-block rental-data)) u0))
                (days-late (/ blocks-late u144))
                (late-fee (if is-late 
                    (* (* (get hourly-rate rental-data) u24) (* days-late LATE-FEE-MULTIPLIER))
                    u0
                ))
                (deposit-to-return (get deposit-held rental-data))
                (deposit-penalty (if (< condition-rating u3) (/ deposit-to-return u2) u0))
                (final-deposit-return (- deposit-to-return deposit-penalty))
                (provider-payment (+ (get total-cost rental-data) deposit-penalty late-fee))
            )
            
            ;; Update rental record
            (map-set rentals
                { rental-id: rental-id }
                (merge rental-data {
                    returned: true,
                    return-block: stacks-block-height,
                    condition-rating: condition-rating,
                    late-fee: late-fee
                })
            )
            
            ;; Return deposit to renter (minus any penalties)
            (if (> final-deposit-return u0)
                (try! (as-contract (stx-transfer? final-deposit-return tx-sender (get renter rental-data))))
                true
            )
            
            ;; Pay provider
            (try! (as-contract (stx-transfer? provider-payment tx-sender (get provider rental-data))))
            
            ;; Update equipment availability and stats
            (map-set equipment
                { equipment-id: (get equipment-id rental-data) }
                (merge equipment-data {
                    available: true,
                    total-rentals: (+ (get total-rentals equipment-data) u1),
                    total-revenue: (+ (get total-revenue equipment-data) (get total-cost rental-data))
                })
            )
            
            ;; Update provider stats
            (map-set providers
                { provider: (get provider rental-data) }
                (merge provider-data {
                    total-rentals: (+ (get total-rentals provider-data) u1),
                    total-revenue: (+ (get total-revenue provider-data) provider-payment)
                })
            )
            
            ;; Update renter stats for late returns
            (if is-late
                (map-set renters
                    { renter: tx-sender }
                    (merge renter-data {
                        late-returns: (+ (get late-returns renter-data) u1)
                    })
                )
                true
            )
            
            (ok true)
        )
    )
)

(define-public (rate-rental 
    (rental-id uint)
    (rating uint))
    (let
        (
            (rental-data (unwrap! (get-rental rental-id) ERR-RENTAL-NOT-FOUND))
            (equipment-data (unwrap! (get-equipment (get equipment-id rental-data)) ERR-EQUIPMENT-NOT-FOUND))
            (is-provider (is-eq tx-sender (get provider rental-data)))
        )
        (asserts! (get returned rental-data) ERR-INVALID-RENTAL)
        (asserts! (or (is-eq tx-sender (get renter rental-data)) is-provider) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= rating u1) (<= rating u5)) ERR-INVALID-RATING)
        
        (if is-provider
            ;; Provider rating renter
            (begin
                (map-set rentals
                    { rental-id: rental-id }
                    (merge rental-data { renter-rating: rating })
                )
                (ok true)
            )
            ;; Renter rating equipment
            (let
                (
                    (current-total (* (get average-rating equipment-data) (get rating-count equipment-data)))
                    (new-count (+ (get rating-count equipment-data) u1))
                    (new-average (/ (+ current-total rating) new-count))
                )
                (map-set equipment
                    { equipment-id: (get equipment-id rental-data) }
                    (merge equipment-data {
                        average-rating: new-average,
                        rating-count: new-count
                    })
                )
                (ok true)
            )
        )
    )
)

;; Research grant functions

(define-public (create-research-grant 
    (name (string-utf8 256))
    (funding-amount uint)
    (eligible-categories (list 10 (string-ascii 50)))
    (max-subsidy-percentage uint))
    (let
        (
            (grant-id (+ (var-get grant-nonce) u1))
        )
        (asserts! (not (var-get protocol-paused)) ERR-NOT-AUTHORIZED)
        (asserts! (> funding-amount u0) ERR-INVALID-PARAMETERS)
        (asserts! (<= max-subsidy-percentage u100) ERR-INVALID-PARAMETERS)
        
        ;; Transfer grant funds to contract
        (try! (stx-transfer? funding-amount tx-sender (as-contract tx-sender)))
        
        ;; Create grant
        (map-set research-grants
            { grant-id: grant-id }
            {
                name: name,
                funding-amount: funding-amount,
                remaining-funds: funding-amount,
                eligible-categories: eligible-categories,
                max-subsidy-percentage: max-subsidy-percentage,
                admin: tx-sender,
                active: true,
                beneficiary-count: u0,
                created-at: stacks-block-height
            }
        )
        
        (var-set grant-nonce grant-id)
        (ok grant-id)
    )
)

(define-public (approve-grant-beneficiary (grant-id uint) (beneficiary principal))
    (let
        (
            (grant-data (unwrap! (get-research-grant grant-id) ERR-GRANT-NOT-FOUND))
            (renter-data (unwrap! (get-renter beneficiary) ERR-NOT-AUTHORIZED))
        )
        (asserts! (is-eq (get admin grant-data) tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (get active grant-data) ERR-INVALID-PARAMETERS)
        
        ;; Approve beneficiary
        (map-set grant-beneficiaries
            { grant-id: grant-id, beneficiary: beneficiary }
            {
                total-subsidy: u0,
                rental-count: u0,
                approved: true
            }
        )
        
        ;; Update renter grant eligibility
        (map-set renters
            { renter: beneficiary }
            (merge renter-data { grant-eligible: true })
        )
        
        ;; Update grant stats
        (map-set research-grants
            { grant-id: grant-id }
            (merge grant-data {
                beneficiary-count: (+ (get beneficiary-count grant-data) u1)
            })
        )
        
        (ok true)
    )
)

(define-private (apply-grant-subsidy 
    (rental-cost uint)
    (grant-id uint)
    (equipment-data (tuple 
        (owner principal)
        (name (string-utf8 256))
        (category (string-ascii 50))
        (description (string-utf8 1024))
        (specifications (string-utf8 512))
        (base-price-per-hour uint)
        (location-hash (buff 32))
        (available bool)
        (total-rentals uint)
        (total-revenue uint)
        (average-rating uint)
        (rating-count uint)
        (last-calibration-block uint)
        (calibration-certificate-hash (buff 32))
        (damage-deposit uint)
        (created-at uint))))
    (let
        (
            (grant-data (unwrap! (get-research-grant grant-id) (ok rental-cost)))
            (beneficiary-data (unwrap! 
                (map-get? grant-beneficiaries { grant-id: grant-id, beneficiary: tx-sender })
                (ok rental-cost)
            ))
        )
        (if (and 
                (get active grant-data)
                (get approved beneficiary-data))
            (let
                (
                    (subsidy-amount (/ (* rental-cost (get max-subsidy-percentage grant-data)) u100))
                    (available-funds (get remaining-funds grant-data))
                    (final-subsidy (min-uint subsidy-amount available-funds))
                    (subsidized-cost (- rental-cost final-subsidy))
                )
                ;; Update grant remaining funds
                (map-set research-grants
                    { grant-id: grant-id }
                    (merge grant-data {
                        remaining-funds: (- available-funds final-subsidy)
                    })
                )
                
                ;; Update beneficiary stats
                (map-set grant-beneficiaries
                    { grant-id: grant-id, beneficiary: tx-sender }
                    (merge beneficiary-data {
                        total-subsidy: (+ (get total-subsidy beneficiary-data) final-subsidy),
                        rental-count: (+ (get rental-count beneficiary-data) u1)
                    })
                )
                
                (ok subsidized-cost)
            )
            (ok rental-cost)
        )
    )
)

;; Dispute resolution functions

(define-public (initiate-dispute 
    (rental-id uint)
    (dispute-type (string-ascii 50))
    (description (string-utf8 512))
    (evidence-hash (buff 32)))
    (let
        (
            (rental-data (unwrap! (get-rental rental-id) ERR-RENTAL-NOT-FOUND))
            (existing-dispute (map-get? disputes { rental-id: rental-id }))
        )
        (asserts! (or 
            (is-eq tx-sender (get renter rental-data))
            (is-eq tx-sender (get provider rental-data)))
            ERR-NOT-AUTHORIZED
        )
        (asserts! (is-none existing-dispute) ERR-DISPUTE-EXISTS)
        
        (map-set disputes
            { rental-id: rental-id }
            {
                initiated-by: tx-sender,
                dispute-type: dispute-type,
                description: description,
                evidence-hash: evidence-hash,
                status: "pending",
                resolution: none,
                resolved-at: none,
                arbitrator: none
            }
        )
        
        (ok true)
    )
)

(define-public (resolve-dispute 
    (rental-id uint)
    (resolution (string-utf8 512))
    (refund-percentage uint))
    (let
        (
            (dispute-data (unwrap! (get-dispute rental-id) ERR-RENTAL-NOT-FOUND))
            (rental-data (unwrap! (get-rental rental-id) ERR-RENTAL-NOT-FOUND))
        )
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
        (asserts! (<= refund-percentage u100) ERR-INVALID-PARAMETERS)
        
        ;; Update dispute status
        (map-set disputes
            { rental-id: rental-id }
            (merge dispute-data {
                status: "resolved",
                resolution: (some resolution),
                resolved-at: (some stacks-block-height),
                arbitrator: (some tx-sender)
            })
        )
        
        ;; Process refund if applicable
        (if (> refund-percentage u0)
            (let
                (
                    (refund-amount (/ (* (get total-cost rental-data) refund-percentage) u100))
                )
                (try! (as-contract (stx-transfer? refund-amount tx-sender (get renter rental-data))))
                (ok true)
            )
            (ok true)
        )
    )
)

;; Stake management

(define-public (increase-stake (amount uint))
    (let
        (
            (existing-provider (map-get? providers { provider: tx-sender }))
            (existing-renter (map-get? renters { renter: tx-sender }))
        )
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        
        ;; Transfer additional stake
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        ;; Update appropriate stake record
        (if (is-some existing-provider)
            (let ((provider-data (unwrap-panic existing-provider)))
                (map-set providers
                    { provider: tx-sender }
                    (merge provider-data {
                        stake-amount: (+ (get stake-amount provider-data) amount)
                    })
                )
                (ok true)
            )
            (if (is-some existing-renter)
                (let ((renter-data (unwrap-panic existing-renter)))
                    (map-set renters
                        { renter: tx-sender }
                        (merge renter-data {
                            stake-amount: (+ (get stake-amount renter-data) amount)
                        })
                    )
                    (ok true)
                )
                ERR-NOT-AUTHORIZED
            )
        )
    )
)

(define-public (withdraw-stake (amount uint))
    (let
        (
            (existing-provider (map-get? providers { provider: tx-sender }))
            (existing-renter (map-get? renters { renter: tx-sender }))
        )
        (asserts! (> amount u0) ERR-INVALID-PARAMETERS)
        
        ;; Update and validate stake record
        (if (is-some existing-provider)
            (let 
                (
                    (provider-data (unwrap-panic existing-provider))
                    (new-stake (- (get stake-amount provider-data) amount))
                )
                (asserts! (>= new-stake MIN-PROVIDER-STAKE) ERR-INSUFFICIENT-STAKE)
                (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
                
                (map-set providers
                    { provider: tx-sender }
                    (merge provider-data { stake-amount: new-stake })
                )
                (ok true)
            )
            (if (is-some existing-renter)
                (let 
                    (
                        (renter-data (unwrap-panic existing-renter))
                        (new-stake (- (get stake-amount renter-data) amount))
                    )
                    (asserts! (>= new-stake MIN-RENTER-STAKE) ERR-INSUFFICIENT-STAKE)
                    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
                    
                    (map-set renters
                        { renter: tx-sender }
                        (merge renter-data { stake-amount: new-stake })
                    )
                    (ok true)
                )
                ERR-NOT-AUTHORIZED
            )
        )
    )
)