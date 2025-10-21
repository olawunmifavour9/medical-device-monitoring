;; Medical Device Monitoring Contract
;; Tracks implantable devices, remote patient monitoring, and device performance analytics

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-DEVICE-NOT-FOUND (err u404))
(define-constant ERR-INVALID-DEVICE (err u400))
(define-constant ERR-PATIENT-NOT-FOUND (err u405))
(define-constant ERR-PROVIDER-NOT-AUTHORIZED (err u403))
(define-constant ERR-PRIVACY-DENIED (err u406))
(define-constant ERR-INVALID-VITALS (err u410))
(define-constant ERR-ALERT-EXISTS (err u409))
(define-constant ERR-INVALID-STATUS (err u420))

;; Data Variables
(define-data-var total-devices uint u0)
(define-data-var total-patients uint u0)
(define-data-var total-providers uint u0)
(define-data-var platform-active bool true)

;; Device registration and tracking
(define-map devices
  { device-id: uint }
  {
    serial-number: (string-ascii 50),
    device-type: (string-ascii 30), ;; "pacemaker", "insulin-pump", "heart-monitor", etc.
    manufacturer: (string-ascii 40),
    model: (string-ascii 30),
    patient: principal,
    registration-date: uint,
    last-maintenance: uint,
    battery-level: uint, ;; percentage 0-100
    firmware-version: (string-ascii 20),
    status: (string-ascii 20), ;; "active", "maintenance", "replaced", "deactivated"
    performance-score: uint ;; 0-100 based on reliability metrics
  }
)

;; Patient information and privacy settings
(define-map patients
  { patient: principal }
  {
    registration-date: uint,
    primary-provider: principal,
    emergency-contact: principal,
    privacy-level: uint, ;; 0=public, 1=providers-only, 2=primary-only, 3=private
    data-sharing-consent: bool,
    active: bool
  }
)

;; Healthcare provider authorization
(define-map providers
  { provider: principal }
  {
    name: (string-ascii 50),
    license-number: (string-ascii 30),
    specialty: (string-ascii 40),
    registration-date: uint,
    verified: bool,
    active: bool
  }
)

;; Patient-provider access permissions
(define-map provider-access
  { patient: principal, provider: principal }
  {
    access-level: uint, ;; 0=none, 1=vitals-only, 2=device-info, 3=full-access
    granted-date: uint,
    expiry-date: uint,
    emergency-access: bool,
    active: bool
  }
)

;; Patient vital signs and device readings
(define-map patient-vitals
  { patient: principal, timestamp: uint }
  {
    device-id: uint,
    heart-rate: uint,
    blood-pressure-systolic: uint,
    blood-pressure-diastolic: uint,
    glucose-level: uint,
    temperature: uint, ;; in celsius * 100 (e.g., 3700 = 37.00 C)
    oxygen-saturation: uint,
    device-battery: uint,
    data-quality: uint, ;; 0-100 signal quality score
    alert-generated: bool
  }
)

;; Device alerts and notifications
(define-map device-alerts
  { alert-id: uint }
  {
    device-id: uint,
    patient: principal,
    alert-type: (string-ascii 30), ;; "battery-low", "malfunction", "abnormal-vitals", "maintenance"
    severity: uint, ;; 1=info, 2=warning, 3=critical, 4=emergency
    message: (string-ascii 200),
    timestamp: uint,
    acknowledged: bool,
    acknowledged-by: (optional principal),
    resolved: bool
  }
)

;; Device performance metrics
(define-map device-performance
  { device-id: uint, date: uint }
  {
    uptime-percentage: uint,
    data-accuracy: uint, ;; percentage of accurate readings
    battery-drain-rate: uint,
    signal-strength: uint,
    error-count: uint,
    maintenance-alerts: uint
  }
)

;; Patient consent and privacy controls
(define-map patient-consent
  { patient: principal }
  {
    vitals-sharing: bool,
    device-data-sharing: bool,
    research-participation: bool,
    anonymized-analytics: bool,
    emergency-override: bool,
    last-updated: uint
  }
)

;; Alert counter for unique IDs
(define-data-var next-alert-id uint u1)

;; Public Functions

;; Register a new medical device
(define-public (register-device 
    (serial-number (string-ascii 50))
    (device-type (string-ascii 30))
    (manufacturer (string-ascii 40))
    (model (string-ascii 30))
    (patient principal)
    (firmware-version (string-ascii 20))
  )
  (let (
    (new-device-id (+ (var-get total-devices) u1))
    (patient-data (map-get? patients { patient: patient }))
  )
    ;; Verify patient exists or auto-register
    (if (is-none patient-data)
      (map-set patients
        { patient: patient }
        {
          registration-date: block-height,
          primary-provider: tx-sender,
          emergency-contact: tx-sender,
          privacy-level: u2,
          data-sharing-consent: false,
          active: true
        }
      )
      true
    )
    
    (map-set devices
      { device-id: new-device-id }
      {
        serial-number: serial-number,
        device-type: device-type,
        manufacturer: manufacturer,
        model: model,
        patient: patient,
        registration-date: block-height,
        last-maintenance: block-height,
        battery-level: u100,
        firmware-version: firmware-version,
        status: "active",
        performance-score: u100
      }
    )
    
    (var-set total-devices new-device-id)
    (if (is-none patient-data) (var-set total-patients (+ (var-get total-patients) u1)) true)
    
    (ok new-device-id)
  )
)

;; Register healthcare provider
(define-public (register-provider 
    (name (string-ascii 50))
    (license-number (string-ascii 30))
    (specialty (string-ascii 40))
  )
  (begin
    (map-set providers
      { provider: tx-sender }
      {
        name: name,
        license-number: license-number,
        specialty: specialty,
        registration-date: block-height,
        verified: false,
        active: true
      }
    )
    (var-set total-providers (+ (var-get total-providers) u1))
    (ok true)
  )
)

;; Record patient vital signs
(define-public (record-vitals
    (device-id uint)
    (heart-rate uint)
    (bp-systolic uint)
    (bp-diastolic uint)
    (glucose uint)
    (temperature uint)
    (oxygen-sat uint)
    (battery uint)
    (data-quality uint)
  )
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    (patient (get patient device-data))
  )
    ;; Verify device belongs to caller or authorized provider
    (asserts! (or 
      (is-eq tx-sender patient)
      (is-authorized-provider patient tx-sender u1)
    ) ERR-NOT-AUTHORIZED)
    
    ;; Validate vital signs are within reasonable ranges
    (asserts! (and 
      (<= heart-rate u300)
      (<= bp-systolic u300)
      (<= bp-diastolic u200)
      (<= glucose u1000)
      (<= temperature u4500)
      (<= oxygen-sat u100)
      (<= battery u100)
      (<= data-quality u100)
    ) ERR-INVALID-VITALS)
    
    (map-set patient-vitals
      { patient: patient, timestamp: block-height }
      {
        device-id: device-id,
        heart-rate: heart-rate,
        blood-pressure-systolic: bp-systolic,
        blood-pressure-diastolic: bp-diastolic,
        glucose-level: glucose,
        temperature: temperature,
        oxygen-saturation: oxygen-sat,
        device-battery: battery,
        data-quality: data-quality,
        alert-generated: false
      }
    )
    
    ;; Update device battery level
    (map-set devices
      { device-id: device-id }
      (merge device-data { battery-level: battery })
    )
    
    ;; Auto-generate alert for critical conditions
    (if (or (< battery u20) (> heart-rate u150) (< oxygen-sat u90))
      (let (
        (alert-id (var-get next-alert-id))
      )
        (map-set device-alerts
          { alert-id: alert-id }
          {
            device-id: device-id,
            patient: patient,
            alert-type: "abnormal-vitals",
            severity: u3,
            message: "Critical vitals detected",
            timestamp: block-height,
            acknowledged: false,
            acknowledged-by: none,
            resolved: false
          }
        )
        (var-set next-alert-id (+ alert-id u1))
        true
      )
      true
    )
    
    (ok true)
  )
)

;; Grant provider access to patient data
(define-public (authorize-provider
    (provider principal)
    (access-level uint)
    (duration-blocks uint)
  )
  (begin
    (asserts! (<= access-level u3) ERR-INVALID-DEVICE)
    
    (map-set provider-access
      { patient: tx-sender, provider: provider }
      {
        access-level: access-level,
        granted-date: block-height,
        expiry-date: (+ block-height duration-blocks),
        emergency-access: (is-eq access-level u3),
        active: true
      }
    )
    
    (ok true)
  )
)

;; Update device status (maintenance, firmware, etc.)
(define-public (update-device-status
    (device-id uint)
    (new-status (string-ascii 20))
    (firmware-version (optional (string-ascii 20)))
  )
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    (patient (get patient device-data))
  )
    ;; Verify authorization
    (asserts! (or 
      (is-eq tx-sender patient)
      (is-authorized-provider patient tx-sender u2)
    ) ERR-NOT-AUTHORIZED)
    
    (map-set devices
      { device-id: device-id }
      (merge device-data {
        status: new-status,
        last-maintenance: block-height,
        firmware-version: (default-to (get firmware-version device-data) firmware-version)
      })
    )
    
    (ok true)
  )
)

;; Set patient privacy controls
(define-public (set-privacy-controls
    (privacy-level uint)
    (vitals-sharing bool)
    (device-sharing bool)
    (research-participation bool)
    (anonymized-analytics bool)
  )
  (begin
    (asserts! (<= privacy-level u3) ERR-INVALID-DEVICE)
    
    (map-set patients
      { patient: tx-sender }
      {
        registration-date: block-height,
        primary-provider: tx-sender,
        emergency-contact: tx-sender,
        privacy-level: privacy-level,
        data-sharing-consent: (or vitals-sharing device-sharing),
        active: true
      }
    )
    
    (map-set patient-consent
      { patient: tx-sender }
      {
        vitals-sharing: vitals-sharing,
        device-data-sharing: device-sharing,
        research-participation: research-participation,
        anonymized-analytics: anonymized-analytics,
        emergency-override: true,
        last-updated: block-height
      }
    )
    
    (ok true)
  )
)

;; Generate device alert
(define-public (generate-alert
    (device-id uint)
    (alert-type (string-ascii 30))
    (severity uint)
    (message (string-ascii 200))
  )
  (let (
    (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    (patient (get patient device-data))
  )
    (asserts! (or 
      (is-eq tx-sender patient)
      (is-authorized-provider patient tx-sender u1)
    ) ERR-NOT-AUTHORIZED)
    
    (unwrap-panic (generate-alert-internal device-id patient alert-type severity message))
    (ok true)
  )
)

;; Internal helper function for alert generation
(define-private (generate-alert-internal
    (device-id uint)
    (patient principal)
    (alert-type (string-ascii 30))
    (severity uint)
    (message (string-ascii 200))
  )
  (let (
    (alert-id (var-get next-alert-id))
  )
    (map-set device-alerts
      { alert-id: alert-id }
      {
        device-id: device-id,
        patient: patient,
        alert-type: alert-type,
        severity: severity,
        message: message,
        timestamp: block-height,
        acknowledged: false,
        acknowledged-by: none,
        resolved: false
      }
    )
    
    (var-set next-alert-id (+ alert-id u1))
    (ok alert-id)
  )
)

;; Helper function to check provider authorization
(define-private (is-authorized-provider (patient principal) (provider principal) (required-level uint))
  (match (map-get? provider-access { patient: patient, provider: provider })
    access-data (
      and 
        (get active access-data)
        (>= (get access-level access-data) required-level)
        (> (get expiry-date access-data) block-height)
    )
    false
  )
)

;; Read-Only Functions

;; Get device information
(define-read-only (get-device-info (device-id uint))
  (ok (map-get? devices { device-id: device-id }))
)

;; Get patient vitals (with privacy check)
(define-read-only (get-patient-vitals (patient principal) (timestamp uint))
  (let (
    (patient-data (map-get? patients { patient: patient }))
    (consent-data (map-get? patient-consent { patient: patient }))
  )
    (match patient-data
      patient-info (
        if (or 
          (is-eq tx-sender patient)
          (is-authorized-provider patient tx-sender u1)
          (and 
            (is-some consent-data)
            (get vitals-sharing (unwrap-panic consent-data))
          )
        )
          (ok (map-get? patient-vitals { patient: patient, timestamp: timestamp }))
          ERR-PRIVACY-DENIED
      )
      ERR-PATIENT-NOT-FOUND
    )
  )
)

;; Get device performance metrics
(define-read-only (get-device-performance (device-id uint) (date uint))
  (ok (map-get? device-performance { device-id: device-id, date: date }))
)

;; Get alert information
(define-read-only (get-alert-info (alert-id uint))
  (match (map-get? device-alerts { alert-id: alert-id })
    alert-data (
      let (
        (patient (get patient alert-data))
      )
        (if (or 
          (is-eq tx-sender patient)
          (is-authorized-provider patient tx-sender u1)
        )
          (ok (some alert-data))
          ERR-PRIVACY-DENIED
        )
    )
    (ok none)
  )
)

;; Check provider access level
(define-read-only (check-provider-access (patient principal) (provider principal))
  (ok (map-get? provider-access { patient: patient, provider: provider }))
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  (ok {
    total-devices: (var-get total-devices),
    total-patients: (var-get total-patients),
    total-providers: (var-get total-providers),
    platform-active: (var-get platform-active)
  })
)

;; Get patient privacy settings
(define-read-only (get-patient-privacy (patient principal))
  (if (is-eq tx-sender patient)
    (ok {
      patient-info: (map-get? patients { patient: patient }),
      consent-info: (map-get? patient-consent { patient: patient })
    })
    ERR-PRIVACY-DENIED
  )
)

;; Verify provider credentials
(define-read-only (get-provider-info (provider principal))
  (ok (map-get? providers { provider: provider }))
)


;; title: device-monitor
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

