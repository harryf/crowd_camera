import CoreLocation

/// Finds where the show is, once, and gives the place a name. A name Harry
/// typed for a spot is remembered and used again within 150 metres.
@MainActor
final class Locator: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func find() async -> (location: CLLocation, place: String?)? {
        let location = await withCheckedContinuation { (done: CheckedContinuation<CLLocation?, Never>) in
            waiting?.resume(returning: nil)
            waiting = done
            // The first time, iOS asks; the answer arrives in
            // locationManagerDidChangeAuthorization, which then asks for the fix.
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .denied, .restricted: waiting = nil; done.resume(returning: nil)
            default: manager.requestLocation()
            }
        }
        guard let location else { return nil }
        if let known = Self.remembered(near: location) { return (location, known) }
        let marks = try? await CLGeocoder().reverseGeocodeLocation(location)
        let mark = marks?.first
        return (location, mark?.areasOfInterest?.first ?? mark?.name ?? mark?.locality)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in self.waiting?.resume(returning: locations.last); self.waiting = nil }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.waiting?.resume(returning: nil); self.waiting = nil }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            let status = self.manager.authorizationStatus
            if status == .authorizedWhenInUse || status == .authorizedAlways, self.waiting != nil {
                self.manager.requestLocation()
            } else if status == .denied || status == .restricted {
                self.waiting?.resume(returning: nil); self.waiting = nil
            }
        }
    }

    // MARK: remembered venue names

    private static let key = "venues"

    static func remember(_ name: String, latitude: Double, longitude: Double) {
        var book = (UserDefaults.standard.array(forKey: key) as? [[String: Any]]) ?? []
        let here = CLLocation(latitude: latitude, longitude: longitude)
        book.removeAll { entry in
            guard let lat = entry["lat"] as? Double, let lon = entry["lon"] as? Double else { return true }
            return CLLocation(latitude: lat, longitude: lon).distance(from: here) < 150
        }
        book.append(["name": name, "lat": latitude, "lon": longitude])
        UserDefaults.standard.set(book, forKey: key)
    }

    static func remembered(near location: CLLocation) -> String? {
        let book = (UserDefaults.standard.array(forKey: key) as? [[String: Any]]) ?? []
        for entry in book {
            if let lat = entry["lat"] as? Double, let lon = entry["lon"] as? Double, let name = entry["name"] as? String,
               CLLocation(latitude: lat, longitude: lon).distance(from: location) < 150 { return name }
        }
        return nil
    }
}
