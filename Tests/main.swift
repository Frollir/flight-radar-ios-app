import Foundation

var failed = 0, passed = 0
func check(_ ok: Bool, _ name: String, line: Int = #line) {
    if ok { passed += 1 } else { failed += 1; print("FAIL line \(line): \(name)") }
}
func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol }

let lhr = Airport(iata: "LHR", icao: "EGLL", name: "Heathrow", city: "London", position: GeoPoint(lat: 51.4706, lon: -0.4619))
let jfk = Airport(iata: "JFK", icao: "KJFK", name: "Kennedy", city: "New York", position: GeoPoint(lat: 40.6398, lon: -73.7789))
let route = FlightRoute(callsign: "BAW117", callsignIATA: "BA117", airline: "British Airways", origin: lhr, destination: jfk)
let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func plane(_ p: GeoPoint, alt: Int = 36000, gs: Double = 480, v: Int = 0, ground: Bool = false, squawk: String? = nil, at: Date = t0) -> Aircraft {
    Aircraft(hex: "4005c1", callsign: "BAW117", position: p, altitudeFt: alt, onGround: ground, speedKt: gs, track: 290, verticalFpm: v, squawk: squawk, seenAt: at)
}

// Geometry
check(near(lhr.position.distanceKm(to: jfk.position), 5540, 15), "LHR-JFK distance")
check(near(lhr.position.bearing(to: jfk.position), 288, 1.5), "LHR-JFK bearing")
let m = lhr.position.moved(km: 100, bearing: 45)
check(near(lhr.position.distanceKm(to: m), 100, 0.01) && near(lhr.position.bearing(to: m), 45, 0.01), "moved")
check(near(GeoPoint(lat: 0, lon: 179.9).moved(km: 50, bearing: 90).lon, -179.65, 0.02), "date line")
check(GeoPoint.compass(359) == "N" && GeoPoint.compass(-90) == "W" && GeoPoint.compass(340) == "N", "compass")

// JSON
let json = """
{"ac":[{"hex":"4005C1","type":"adsb_icao","flight":"BAW117  ","r":"G-XWBA","t":"A35K","desc":"AIRBUS A-350-1000","alt_baro":36000,"gs":481.2,"track":288.4,"baro_rate":-64,"squawk":"2214","category":"A5","lat":51.9,"lon":-9.1,"seen_pos":2.5},
{"hex":"~ab12","alt_baro":"ground","lat":51.4,"lon":-0.4},{"hex":"aaaaaa","alt_baro":1000},{"flight":"no hex"},{"hex":"bbbbbb","alt_baro":"odd","lat":1,"lon":1},
{"hex":"cccccc","alt_geom":900,"lastPosition":{"lat":50.0,"lon":1.0,"nic":8,"rc":186,"seen_pos":90}}],"msg":"No error","now":1,"total":6}
"""
let list = try JSONDecoder().decode(ADSBResponse.self, from: Data(json.utf8)).aircraft(receivedAt: t0)
check(list.count == 3, "bad records dropped, got \(list.count)")
check(list[0].hex == "4005c1" && list[0].callsign == "BAW117" && list[0].altitudeFt == 36000, "main record")
check(list[0].seenAt == t0.addingTimeInterval(-2.5), "position age")
check(list[1].onGround && list[1].phase == .ground, "ground record")
check(list[2].altitudeFt == 900 && list[2].seenAt == t0.addingTimeInterval(-90), "last position record")
let rj = """
{"response":{"flightroute":{"callsign":"BA117","callsign_icao":"BAW117","callsign_iata":"BA117","airline":{"name":"British Airways","icao":"BAW"},"origin":{"iata_code":"LHR","icao_code":"EGLL","latitude":51.4706,"longitude":-0.4619,"municipality":"London","name":"H"},"destination":{"iata_code":"JFK","icao_code":"KJFK","latitude":40.6398,"longitude":-73.7789,"municipality":"New York","name":"K"}}}}
"""
let r2 = try JSONDecoder().decode(RouteResponse.self, from: Data(rj.utf8)).route
check(r2?.callsign == "BAW117" && r2?.destination.code == "JFK", "route")

// Prediction
let mid = lhr.position.moved(km: 2000, bearing: 288)
check(near(plane(mid).position.distanceKm(to: plane(mid).predicted(at: t0.addingTimeInterval(30))), 480 * 1.852 / 120, 0.01), "prediction")
check(plane(mid).predicted(at: t0.addingTimeInterval(900)) == plane(mid).predicted(at: t0.addingTimeInterval(60)), "prediction limit")
check(plane(mid, ground: true).predicted(at: t0.addingTimeInterval(30)) == mid, "ground does not move")

// Route estimate
let e = route.estimate(for: plane(mid), now: t0)
check(near(e.progress, 0.36, 0.02), "progress \(e.progress)")
check(near(e.eta!.timeIntervalSince(t0) / 3600, 4.1, 0.15), "eta \(e.eta!.timeIntervalSince(t0) / 3600)")
check(route.fits(plane(mid)) && !route.fits(plane(GeoPoint(lat: -33, lon: 151))), "route check")

// QTR78R report: MXP-ORD route, but at 4,200 ft over London
let mxp = Airport(iata: "MXP", icao: "LIMC", name: "", city: "Milan", position: GeoPoint(lat: 45.6306, lon: 8.7281))
let ord = Airport(iata: "ORD", icao: "KORD", name: "", city: "Chicago", position: GeoPoint(lat: 41.9786, lon: -87.9048))
let wrong = FlightRoute(callsign: "QTR78R", origin: mxp, destination: ord)
let london = GeoPoint(lat: 51.5, lon: 0.0)
check(!wrong.fits(plane(london, alt: 4200, gs: 184)), "low aircraft far from both airports")
check(wrong.fits(plane(london, alt: 36000)), "same place at cruise altitude")
check(route.fits(plane(lhr.position.moved(km: 20, bearing: 90), alt: 4200)), "low near origin")
let dropped = TrackEngine.step(TrackedFlight(id: "q", title: "QTR78R", route: wrong), with: plane(london, alt: 4200, gs: 184, v: -800), now: t0).0
check(dropped.route == nil && dropped.eta == nil, "wrong route removed")

// Full flight
var f = TrackedFlight(id: "x", title: "BAW117", callsign: "BAW117", route: route)
var now = t0
func step(_ a: Aircraft?) -> [FlightEvent] { let r = TrackEngine.step(f, with: a, now: now); f = r.0; return r.1 }
check(step(nil).isEmpty && f.phase == .waiting, "waits")
check(step(plane(lhr.position, alt: 0, gs: 5, ground: true)) == [.signalFound] && f.phase == .ground, "found on ground")
check(step(plane(lhr.position, alt: 0, gs: 5, ground: true)).isEmpty, "no repeat")
check(step(plane(lhr.position.moved(km: 5, bearing: 288), alt: 1500, gs: 170, v: 2200)) == [.tookOff] && f.phase == .climbing, "takeoff")
check(step(plane(mid)).isEmpty && f.phase == .cruising && f.eta != nil, "cruise")
now = t0.addingTimeInterval(300); check(step(nil).isEmpty && f.phase == .cruising, "short gap")
now = t0.addingTimeInterval(700); check(step(nil) == [.signalLost] && f.phase == .lost, "lost")
check(step(nil).isEmpty, "lost once")
check(step(plane(mid, at: t0)).isEmpty && f.phase == .lost, "old report stays lost")
now = t0.addingTimeInterval(800)
check(step(plane(mid, squawk: "7700", at: now)).count == 1 && f.phase == .cruising, "emergency")
check(step(plane(mid, squawk: "7700", at: now)).isEmpty, "emergency once")
let close = jfk.position.moved(km: 200, bearing: 60)
let ev = step(plane(close, alt: 20000, gs: 400, v: -1500, at: now))
if case .arrivingSoon(let min)? = ev.first { check((20...30).contains(min), "arrival minutes \(min)") } else { check(false, "arrival event") }
check(step(plane(close, alt: 20000, gs: 400, v: -1500, at: now)).isEmpty, "arrival once")
let beforeLanding = f
check(step(plane(jfk.position, alt: 0, gs: 60, ground: true, at: now)) == [.landed] && f.phase == .landed && f.eta == nil, "landed")
check(step(plane(jfk.position, alt: 0, gs: 0, ground: true, at: now)).isEmpty, "landed once")
f = beforeLanding
_ = step(plane(jfk.position.moved(km: 8, bearing: 60), alt: 1200, gs: 140, v: -700, at: now))
now = now.addingTimeInterval(700)
check(step(nil) == [.probablyLanded] && f.phase == .landed, "low signal loss near destination")

// Nearby
var nf = NearbyFilter()
let me = lhr.position
let a1 = plane(me.moved(km: 5, bearing: 0), alt: 3000)
check(nf.pick([a1], around: me, radiusKm: 10, maxAltFt: 5000, now: t0).count == 1, "nearby")
check(nf.pick([a1], around: me, radiusKm: 10, maxAltFt: 5000, now: t0.addingTimeInterval(600)).isEmpty, "nearby quiet time")
check(nf.pick([a1], around: me, radiusKm: 10, maxAltFt: 5000, now: t0.addingTimeInterval(3000)).count == 1, "nearby again")
nf = NearbyFilter()
check(nf.pick([a1], around: me, radiusKm: 4, maxAltFt: 5000, now: t0).isEmpty && nf.pick([a1], around: me, radiusKm: 9, maxAltFt: 2000, now: t0).isEmpty, "nearby limits")

// Units and paths
check(UnitSystem.metric.altitude(10000).contains("048 m") && UnitSystem.aviation.speed(nil) == "–", "units")
check(FlightAPI.path(.area(me, radiusNm: 900)) == "/point/51.4706/-0.4619/250", "area path")
check(FlightAPI.path(.registration("g-xwba")) == "/reg/G-XWBA" && FlightAPI.path(.callsign("A/B")) == "/callsign/A%2FB", "escaped path")

// Network with a local server: first source fails, second one answers
if let port = ProcessInfo.processInfo.environment["PORT"] {
    let b = "http://127.0.0.1:\(port)"
    let api = FlightAPI(sources: [.init(name: "bad", base: b + "/bad", minInterval: 0.3), .init(name: "ok", base: b + "/ok", minInterval: 0.3)], routeBase: b + "/route/")
    let s = Date()
    let r = try await api.fetch(.hex("4005c1"))
    check(r.count == 1, "fallback source")
    _ = try await api.fetch(.hex("4005c1"))
    check(Date().timeIntervalSince(s) >= 0.29, "rate limit")
    let none = try await api.route(for: "NONE1")
    check(none == nil, "unknown route")
    let dead = FlightAPI(sources: [.init(name: "bad", base: b + "/bad", minInterval: 0)], routeBase: b)
    do { _ = try await dead.fetch(.hex("a")); check(false, "must throw") } catch { check(error is APIError, "error type") }
    do { _ = try await dead.fetch(.hex("a")); check(false, "must throw") } catch APIError.busy { check(true, "") }
}
print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
