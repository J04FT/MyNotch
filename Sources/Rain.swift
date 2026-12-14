import Foundation

// Will it rain soon? Uses Open-Meteo's free 15-minute forecast (no key needed).
// Only works once you've typed your town in the menu. Nothing is sent before that.
enum Rain {
    static var town: String { return UserDefaults.standard.string(forKey: "town") ?? "" }

    static func json(_ url: URL, _ done: @escaping ([String: Any]?) -> Void) {
        URLSession.shared.dataTask(with: url) { data, _, _ in
            done(data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])
        }.resume()
    }

    // Turns a town name into a map position and remembers it.
    static func setTown(_ name: String, _ done: @escaping (String?) -> Void) {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "1")]
        json(c.url!) { j in
            DispatchQueue.main.async {
                guard let r = (j?["results"] as? [[String: Any]])?.first,
                      let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double,
                      let found = r["name"] as? String else { done(nil); return }
                UserDefaults.standard.set(found, forKey: "town")
                UserDefaults.standard.set(lat, forKey: "lat")
                UserDefaults.standard.set(lon, forKey: "lon")
                done(found + ", " + (r["country"] as? String ?? ""))
            }
        }
    }

    // mins = minutes until rain in the next 2 hours, -1 if dry. raining = it's raining now.
    static func check(_ done: @escaping (Int, Bool) -> Void) {
        if town.isEmpty { return }
        let lat = UserDefaults.standard.double(forKey: "lat"), lon = UserDefaults.standard.double(forKey: "lon")
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&minutely_15=precipitation&current=precipitation&forecast_minutely_15=10&past_minutely_15=1&timeformat=unixtime")!
        json(url) { j in
            guard let m = j?["minutely_15"] as? [String: Any], let times = m["time"] as? [Double],
                  let rain = m["precipitation"] as? [Any] else { return }
            let now = Date().timeIntervalSince1970
            var raining = ((j?["current"] as? [String: Any])?["precipitation"] as? Double ?? 0) >= 0.1
            var mins = -1
            for (t, p) in zip(times, rain) {
                let in_ = Int((t - now) / 60)
                let wet = (p as? Double ?? 0) >= 0.1
                if wet && in_ > -15 && in_ <= 0 { raining = true }
                if wet && in_ > 0 && in_ <= 120 && mins < 0 { mins = in_ }
            }
            DispatchQueue.main.async { done(mins, raining) }
        }
    }

    // Temperature and weather code right now, for the lock screen Weather widget
    static func current(_ done: @escaping (Double, Int) -> Void) {
        if town.isEmpty { return }
        let lat = UserDefaults.standard.double(forKey: "lat"), lon = UserDefaults.standard.double(forKey: "lon")
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code")!
        json(url) { j in
            guard let c = j?["current"] as? [String: Any], let t = c["temperature_2m"] as? Double else { return }
            let code = (c["weather_code"] as? Int) ?? Int((c["weather_code"] as? Double) ?? 3)
            DispatchQueue.main.async { done(t, code) }
        }
    }
}
