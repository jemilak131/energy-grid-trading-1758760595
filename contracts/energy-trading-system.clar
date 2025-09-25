;; energy-trading-system
;; P2P energy trading platform facilitating direct energy trades between renewable
;; energy producers and consumers with automated grid balancing and settlements

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_INVALID_AMOUNT (err u101))
(define-constant ERR_INSUFFICIENT_BALANCE (err u102))
(define-constant ERR_TRADE_NOT_FOUND (err u103))
(define-constant ERR_TRADE_ALREADY_SETTLED (err u104))
(define-constant ERR_INVALID_PRICE (err u105))
(define-constant ERR_PRODUCER_NOT_FOUND (err u106))
(define-constant ERR_CONSUMER_NOT_FOUND (err u107))
(define-constant ERR_INSUFFICIENT_ENERGY (err u108))
(define-constant ERR_TRADE_EXPIRED (err u109))
(define-constant ERR_GRID_BALANCING_FAILED (err u110))

;; Grid stability parameters
(define-constant MIN_GRID_FREQUENCY u4995) ;; 49.95 Hz
(define-constant MAX_GRID_FREQUENCY u5005) ;; 50.05 Hz
(define-constant MAX_ENERGY_PER_TRADE u10000) ;; 100 kWh
(define-constant MIN_ENERGY_PER_TRADE u1) ;; 0.01 kWh

;; data maps and vars
;; Energy producer registration and management
(define-map energy-producers
  { producer: principal }
  {
    name: (string-ascii 64),
    energy-type: (string-ascii 32),
    capacity: uint,
    available-energy: uint,
    price-per-kwh: uint,
    location: (string-ascii 128),
    certification: (string-ascii 64),
    total-sold: uint,
    reputation-score: uint,
    is-active: bool
  }
)

;; Energy consumer registration and management
(define-map energy-consumers
  { consumer: principal }
  {
    name: (string-ascii 64),
    energy-demand: uint,
    max-price: uint,
    location: (string-ascii 128),
    consumption-history: uint,
    preference: (string-ascii 32),
    is-active: bool
  }
)

;; Energy trading records
(define-map energy-trades
  { trade-id: uint }
  {
    producer: principal,
    consumer: principal,
    energy-amount: uint,
    price-per-kwh: uint,
    total-cost: uint,
    trade-timestamp: uint,
    settlement-timestamp: (optional uint),
    status: (string-ascii 16),
    grid-impact: uint,
    quality-score: uint
  }
)

;; Grid balancing data
(define-map grid-status
  { timestamp: uint }
  {
    total-supply: uint,
    total-demand: uint,
    grid-frequency: uint,
    stability-score: uint,
    emergency-reserves: uint
  }
)

;; Carbon credits tracking
(define-map carbon-credits
  { producer: principal }
  {
    total-credits: uint,
    available-credits: uint,
    credit-price: uint,
    last-updated: uint
  }
)

;; Contract state variables
(define-data-var trade-counter uint u0)
(define-data-var total-energy-traded uint u0)
(define-data-var total-revenue uint u0)
(define-data-var grid-emergency-mode bool false)
(define-data-var contract-paused bool false)

;; private functions
;; Calculate grid stability impact of a trade
(define-private (calculate-grid-impact (energy-amount uint) (location-hash uint))
  (let (
    (base-impact (* energy-amount u10))
    (location-factor (mod location-hash u100))
  )
    (+ base-impact location-factor)
  )
)

;; Validate energy quality score
(define-private (calculate-quality-score (producer principal) (energy-type (string-ascii 32)))
  (let (
    (producer-data (unwrap! (map-get? energy-producers { producer: producer }) u0))
    (reputation (get reputation-score producer-data))
    (base-quality u85)
  )
    (if (is-eq energy-type "solar")
      (+ base-quality u10)
      (if (is-eq energy-type "wind")
        (+ base-quality u8)
        (if (is-eq energy-type "hydro")
          (+ base-quality u12)
          base-quality
        )
      )
    )
  )
)

;; Check grid stability before allowing trade
(define-private (validate-grid-stability (energy-amount uint))
  (let (
    (current-timestamp (+ stx-liquid-supply u1))
    (grid-data (default-to
      { total-supply: u0, total-demand: u0, grid-frequency: u5000, stability-score: u100, emergency-reserves: u1000 }
      (map-get? grid-status { timestamp: current-timestamp })
    ))
  )
    (and
      (>= (get grid-frequency grid-data) MIN_GRID_FREQUENCY)
      (<= (get grid-frequency grid-data) MAX_GRID_FREQUENCY)
      (>= (get stability-score grid-data) u70)
      (not (var-get grid-emergency-mode))
    )
  )
)

;; Update producer reputation based on successful trades
(define-private (update-producer-reputation (producer principal) (trade-success bool))
  (let (
    (current-data (unwrap! (map-get? energy-producers { producer: producer }) false))
    (current-reputation (get reputation-score current-data))
    (reputation-change (if trade-success u5 (- u0 u10)))
    (new-reputation (if (> (+ current-reputation reputation-change) u1000)
      u1000
      (+ current-reputation reputation-change)
    ))
  )
    (map-set energy-producers
      { producer: producer }
      (merge current-data { reputation-score: new-reputation })
    )
    true
  )
)

;; public functions
;; Register as an energy producer
(define-public (register-producer (name (string-ascii 64)) (energy-type (string-ascii 32)) (capacity uint) (price-per-kwh uint) (location (string-ascii 128)) (certification (string-ascii 64)))
  (begin
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (> capacity u0) ERR_INVALID_AMOUNT)
    (asserts! (> price-per-kwh u0) ERR_INVALID_PRICE)
    (map-set energy-producers
      { producer: tx-sender }
      {
        name: name,
        energy-type: energy-type,
        capacity: capacity,
        available-energy: capacity,
        price-per-kwh: price-per-kwh,
        location: location,
        certification: certification,
        total-sold: u0,
        reputation-score: u100,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Register as an energy consumer
(define-public (register-consumer (name (string-ascii 64)) (energy-demand uint) (max-price uint) (location (string-ascii 128)) (preference (string-ascii 32)))
  (begin
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (> energy-demand u0) ERR_INVALID_AMOUNT)
    (asserts! (> max-price u0) ERR_INVALID_PRICE)
    (map-set energy-consumers
      { consumer: tx-sender }
      {
        name: name,
        energy-demand: energy-demand,
        max-price: max-price,
        location: location,
        consumption-history: u0,
        preference: preference,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Create a new energy trade
(define-public (create-energy-trade (producer principal) (energy-amount uint) (agreed-price uint))
  (let (
    (trade-id (+ (var-get trade-counter) u1))
    (current-timestamp (+ stx-liquid-supply u1))
    (producer-data (unwrap! (map-get? energy-producers { producer: producer }) ERR_PRODUCER_NOT_FOUND))
    (consumer-data (unwrap! (map-get? energy-consumers { consumer: tx-sender }) ERR_CONSUMER_NOT_FOUND))
    (total-cost (* energy-amount agreed-price))
    (location-hash (len (get location producer-data)))
    (grid-impact (calculate-grid-impact energy-amount location-hash))
    (quality-score (calculate-quality-score producer (get energy-type producer-data)))
  )
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (and (>= energy-amount MIN_ENERGY_PER_TRADE) (<= energy-amount MAX_ENERGY_PER_TRADE)) ERR_INVALID_AMOUNT)
    (asserts! (>= (get available-energy producer-data) energy-amount) ERR_INSUFFICIENT_ENERGY)
    (asserts! (>= (get max-price consumer-data) agreed-price) ERR_INVALID_PRICE)
    (asserts! (and (get is-active producer-data) (get is-active consumer-data)) ERR_NOT_AUTHORIZED)
    (asserts! (validate-grid-stability energy-amount) ERR_GRID_BALANCING_FAILED)
    
    ;; Create the trade record
    (map-set energy-trades
      { trade-id: trade-id }
      {
        producer: producer,
        consumer: tx-sender,
        energy-amount: energy-amount,
        price-per-kwh: agreed-price,
        total-cost: total-cost,
        trade-timestamp: current-timestamp,
        settlement-timestamp: none,
        status: "pending",
        grid-impact: grid-impact,
        quality-score: quality-score
      }
    )
    
    ;; Update producer's available energy
    (map-set energy-producers
      { producer: producer }
      (merge producer-data { available-energy: (- (get available-energy producer-data) energy-amount) })
    )
    
    ;; Update counter and totals
    (var-set trade-counter trade-id)
    (var-set total-energy-traded (+ (var-get total-energy-traded) energy-amount))
    
    (ok trade-id)
  )
)

;; Settle an energy trade (automated settlement)
(define-public (settle-trade (trade-id uint))
  (let (
    (trade-data (unwrap! (map-get? energy-trades { trade-id: trade-id }) ERR_TRADE_NOT_FOUND))
    (current-timestamp (+ stx-liquid-supply u1))
    (producer (get producer trade-data))
    (consumer (get consumer trade-data))
  )
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (is-eq (get status trade-data) "pending") ERR_TRADE_ALREADY_SETTLED)
    (asserts! (or (is-eq tx-sender producer) (is-eq tx-sender consumer) (is-eq tx-sender CONTRACT_OWNER)) ERR_NOT_AUTHORIZED)
    
    ;; Update trade status
    (map-set energy-trades
      { trade-id: trade-id }
      (merge trade-data {
        settlement-timestamp: (some current-timestamp),
        status: "settled"
      })
    )
    
    ;; Update producer statistics
    (let ((producer-data (unwrap! (map-get? energy-producers { producer: producer }) ERR_PRODUCER_NOT_FOUND)))
      (map-set energy-producers
        { producer: producer }
        (merge producer-data { 
          total-sold: (+ (get total-sold producer-data) (get energy-amount trade-data))
        })
      )
    )
    
    ;; Update consumer consumption history
    (let ((consumer-data (unwrap! (map-get? energy-consumers { consumer: consumer }) ERR_CONSUMER_NOT_FOUND)))
      (map-set energy-consumers
        { consumer: consumer }
        (merge consumer-data {
          consumption-history: (+ (get consumption-history consumer-data) (get energy-amount trade-data))
        })
      )
    )
    
    ;; Update reputation and revenue
    (update-producer-reputation producer true)
    (var-set total-revenue (+ (var-get total-revenue) (get total-cost trade-data)))
    
    (ok true)
  )
)

;; Update grid status for balancing
(define-public (update-grid-status (total-supply uint) (total-demand uint) (grid-frequency uint) (stability-score uint) (emergency-reserves uint))
  (let (
    (current-timestamp (+ stx-liquid-supply u1))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (not (var-get contract-paused)) (err u999))
    
    (map-set grid-status
      { timestamp: current-timestamp }
      {
        total-supply: total-supply,
        total-demand: total-demand,
        grid-frequency: grid-frequency,
        stability-score: stability-score,
        emergency-reserves: emergency-reserves
      }
    )
    
    ;; Check if emergency mode should be activated
    (if (or (< grid-frequency MIN_GRID_FREQUENCY) (> grid-frequency MAX_GRID_FREQUENCY) (< stability-score u50))
      (var-set grid-emergency-mode true)
      (var-set grid-emergency-mode false)
    )
    
    (ok true)
  )
)

;; Add carbon credits for renewable energy production
(define-public (add-carbon-credits (producer principal) (credits uint) (credit-price uint))
  (let (
    (current-credits (default-to { total-credits: u0, available-credits: u0, credit-price: u0, last-updated: u0 }
                                  (map-get? carbon-credits { producer: producer })))
    (current-timestamp (+ stx-liquid-supply u1))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (asserts! (not (var-get contract-paused)) (err u999))
    (asserts! (is-some (map-get? energy-producers { producer: producer })) ERR_PRODUCER_NOT_FOUND)
    
    (map-set carbon-credits
      { producer: producer }
      {
        total-credits: (+ (get total-credits current-credits) credits),
        available-credits: (+ (get available-credits current-credits) credits),
        credit-price: credit-price,
        last-updated: current-timestamp
      }
    )
    
    (ok true)
  )
)

;; Emergency pause contract (admin only)
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set contract-paused true)
    (var-set grid-emergency-mode true)
    (ok true)
  )
)

;; Resume contract operations (admin only)
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set contract-paused false)
    (var-set grid-emergency-mode false)
    (ok true)
  )
)

;; Read-only functions for data access
(define-read-only (get-producer-info (producer principal))
  (map-get? energy-producers { producer: producer })
)

(define-read-only (get-consumer-info (consumer principal))
  (map-get? energy-consumers { consumer: consumer })
)

(define-read-only (get-trade-info (trade-id uint))
  (map-get? energy-trades { trade-id: trade-id })
)

(define-read-only (get-carbon-credits-info (producer principal))
  (map-get? carbon-credits { producer: producer })
)

(define-read-only (get-contract-stats)
  {
    total-trades: (var-get trade-counter),
    total-energy-traded: (var-get total-energy-traded),
    total-revenue: (var-get total-revenue),
    emergency-mode: (var-get grid-emergency-mode),
    contract-paused: (var-get contract-paused)
  }
)

