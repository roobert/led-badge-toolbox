import CoreLocation
import MapKit
import SwiftUI

enum LocationDisplay: String, CaseIterable {
    case coordinates = "Coordinates"
    case split = "Split"
    case alternate = "Alternate"

    var caption: String {
        switch self {
        case .coordinates: "Latitude above longitude."
        case .split: "Coordinates scroll above the street address."
        case .alternate: "Alternates between coordinates and the street address."
        }
    }

    func display(_ position: CLLocationCoordinate2D, street: String?, elapsed: TimeInterval) -> (String, TimeInterval) {
        let latitude = String(format: "%.5f", position.latitude)
        let longitude = String(format: "%.5f", position.longitude)
        let pair = latitude + "|" + longitude
        guard self != .coordinates, let street, !street.isEmpty else { return (pair, elapsed) }
        let line = street.replacingOccurrences(of: "|", with: " ")
        if self == .split { return ("\(latitude) \(longitude)|\(line)", elapsed) }

        // Allow a complete pass of the longest scrolling address line at ten pixels per second.
        let longest = LiveRenderer.rows(line, style: .double).map {
            Int(small_width($0, Int32($0.utf8.count)))
        }.max() ?? 0
        let streetTime = max(6, Double(longest + 8) / 10)
        let phase = elapsed.truncatingRemainder(dividingBy: 6 + streetTime)
        return phase < 6 ? (pair, phase) : (line, phase - 6)
    }
}

enum StreetLookup {
    // A landmark's full address may start with the place name, above its street.
    static func streetLine(_ shortAddress: String?, city: String?, context: String?) -> String? {
        guard var street = shortAddress?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        for locality in [context, city].compactMap({ $0 }) where !locality.isEmpty {
            if street == locality { return nil }
            let suffix = ", " + locality
            if street.hasSuffix(suffix) { street.removeLast(suffix.count) }
        }
        return street.isEmpty ? nil : street
    }

    static func address(at position: CLLocation) async throws -> String? {
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: position) else { return nil }
            let items = try await withTaskCancellationHandler {
                try await request.mapItems
            } onCancel: { request.cancel() }
            guard let item = items.first else { return nil }
            let parts = item.addressRepresentations
            return streetLine(item.address?.shortAddress, city: parts?.cityName, context: parts?.cityWithContext)
        } else {
            let geocoder = CLGeocoder()
            let places = try await withTaskCancellationHandler {
                try await geocoder.reverseGeocodeLocation(position)
            } onCancel: { geocoder.cancelGeocode() }
            guard let place = places.first, let street = place.thoroughfare else { return nil }
            return [place.subThoroughfare, street].compactMap { $0 }.joined(separator: " ")
        }
    }

    static func shouldRequest(_ position: CLLocation, last: CLLocation?, elapsed: TimeInterval,
                              hasAddress: Bool) -> Bool {
        guard (0...100).contains(position.horizontalAccuracy), elapsed >= 60 else { return false }
        guard let last, hasAddress else { return true }
        return position.distance(from: last) >= 35
    }
}

@MainActor
final class Coordinates: NSObject, @preconcurrency CLLocationManagerDelegate, ObservableObject {
    var onUpdate: (() -> Void)?
    @Published private(set) var status = "Waiting for location…"
    private var manager: CLLocationManager?
    private var paused = false
    private var fix: CLLocation?
    private var message = "LOCATING"
    private var display = LocationDisplay.split
    private var started: TimeInterval = 0
    private var lastRequest: TimeInterval = -.infinity
    private var lookup: Task<Void, Never>?
    private var origin: CLLocation?
    private var street: String?

    func setActive(_ active: Bool, display mode: LocationDisplay = .split,
                   streaming: Bool = false, foreground: Bool = true, reconnecting: Bool = false) {
        if !active {
            guard let manager else { return }
            if paused && reconnecting { return }
            manager.stopUpdatingLocation()
            clear("LOCATING", status: "Waiting for location…")
            // Retain the previously authorized session during a link interruption.
            // Never start a new permission request from a background reconnect.
            paused = reconnecting
            if paused { return }
            manager.allowsBackgroundLocationUpdates = false
            manager.delegate = nil
            self.manager = nil
            return
        }
        let time = LiveTime.now
        if mode != display || manager == nil {
            started = time
            display = mode
            if mode == .coordinates { clearAddress() }
        }
        if manager == nil {
            // Start the authorization flow only from a visible app.
            guard foreground else { return }
            // Core Location delivers callbacks on the run loop where this manager is created.
            let manager = CLLocationManager()
            self.manager = manager
            manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            manager.showsBackgroundLocationIndicator = true
            manager.allowsBackgroundLocationUpdates = streaming
            manager.delegate = self
            locationManagerDidChangeAuthorization(manager)
        } else if let manager, paused || streaming != manager.allowsBackgroundLocationUpdates {
            let resume = paused
            paused = false
            manager.allowsBackgroundLocationUpdates = streaming
            if resume || (streaming && foreground) { locationManagerDidChangeAuthorization(manager) }
        }
        guard display != .coordinates, let fix else { return }
        if let origin, fix.distance(from: origin) >= 80 {
            clearAddress()
            status = "Waiting for a new address…"
        }
        guard lookup == nil else { return }
        guard fix.horizontalAccuracy <= 100 else {
            if street != nil { clearAddress() }
            if status != "Waiting for a precise location…" { status = "Waiting for a precise location…" }
            return
        }
        guard StreetLookup.shouldRequest(fix, last: origin, elapsed: time - lastRequest,
                                         hasAddress: street != nil) else {
            if street == nil && status == "Waiting for location…" { status = "Waiting for a new address…" }
            return
        }
        origin = fix
        lastRequest = time
        status = "Finding street…"
        lookup = Task { [weak self] in
            let result = try? await StreetLookup.address(at: fix)
            guard !Task.isCancelled, let self else { return }
            self.lookup = nil
            guard let current = self.fix, current.distance(from: fix) < 80,
                  current.horizontalAccuracy <= 100 else {
                self.clearAddress()
                self.status = "Waiting for a new address…"
                return
            }
            self.street = result?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if let street = self.street, !street.isEmpty {
                self.started = LiveTime.now
                self.status = street
            } else {
                self.street = nil
                self.status = "No street found. Showing coordinates."
            }
            self.onUpdate?()
        }
    }

    func frame(time: TimeInterval) -> Data {
        guard let fix else { return LiveRenderer.frame(message, style: .double, time: time) }
        let (text, offset) = display.display(fix.coordinate, street: street, elapsed: max(0, time - started))
        return LiveRenderer.frame(text, style: .double, time: offset)
    }

    private func clearAddress() {
        lookup?.cancel()
        lookup = nil
        origin = nil
        street = nil
        status = "Waiting for location…"
    }

    private func clear(_ message: String, status: String) {
        fix = nil
        clearAddress()
        self.message = message
        self.status = status
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard self.manager === manager, !paused else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            if UIApplication.shared.applicationState == .active { manager.requestWhenInUseAuthorization() }
        case .authorizedAlways, .authorizedWhenInUse: manager.startUpdatingLocation()
        default:
            manager.stopUpdatingLocation()
            clear("LOCATION|DENIED", status: "Allow location access in Settings.")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard self.manager === manager, !paused, let position = locations.last, position.horizontalAccuracy >= 0,
              abs(position.timestamp.timeIntervalSinceNow) < 60 else { return }
        fix = position
        onUpdate?()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard self.manager === manager, !paused else { return }
        clear("NO|LOCATION", status: "Waiting for location…")
    }
}
