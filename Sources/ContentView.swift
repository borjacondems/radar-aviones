import AppKit
import MapKit
import SwiftUI

struct ContentView: View {
    @StateObject private var model = RadarModel()
    @State private var location = LocationProvider()
    @State private var camera: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 40.4168, longitude: -3.7038),
        span: MKCoordinateSpan(latitudeDelta: 4, longitudeDelta: 4)))
    @State private var follow = true
    @State private var showOthers = true

    var body: some View {
        VStack(spacing: 14) {
            StatusBar(model: model)
                .padding(.leading, 72) // deja sitio a los botones de la ventana
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 22) {
                    TerminalPanel(title: "MAPA DE SITUACIÓN",
                                  trailing: "RANGO \(Int((Double(RadarModel.searchNM) * 1.852).rounded())) KM  ·  \(follow ? "SIGUIENDO" : "LIBRE")",
                                  fill: true) {
                        map
                    }
                    HStack(alignment: .top, spacing: 14) {
                        TerminalPanel(title: "CONTACTOS", trailing: "MÁS CERCANOS PRIMERO", fill: true) {
                            ContactList(model: model)
                        }
                        TerminalPanel(title: "IMAGEN", fill: true) {
                            PhotoView(photo: model.photo, alt: model.closest?.aircraft.registration ?? "")
                        }
                        .frame(width: 300)
                    }
                    .frame(height: 226)
                }
                InfoPanel(model: model, onRetry: { location.request() })
                    .frame(width: 440)
            }
            .padding(.top, 8)
            FunctionBar(filter: $model.useFilter, showOthers: $showOthers, follow: follow,
                        onLocate: { location.request() },
                        onFollow: { follow = true; recenter() })
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .foregroundStyle(CRT.green)
        .font(CRT.font(14))
        .background(CRT.background)
        .overlay(Scanlines())
        .overlay(Vignette())
        .background(WindowStyler())
        .preferredColorScheme(.dark)
        .onAppear {
            location.onLocation = { model.setPoint($0) }
            location.onFailure = { model.locationFailed($0) }
            if let p = WindowShot.point { model.setPoint(p) } else { location.request() }
        }
        .onChange(of: model.pointID) { _, _ in
            follow = true
            recenter()
        }
        .onChange(of: model.closest) { _, _ in recenter() }
    }

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera, interactionModes: [.pan, .zoom]) {
                if let me = model.me {
                    // Anillos de distancia alrededor de tu posición.
                    ForEach([10.0, 25.0, 50.0], id: \.self) { km in
                        MapCircle(center: me, radius: km * 1000)
                            .foregroundStyle(.clear)
                            .stroke(CRT.green.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 5]))
                        Annotation("\(Int(km)) KM", coordinate: CLLocationCoordinate2D(latitude: me.latitude + km / 111.2, longitude: me.longitude), anchor: .bottom) {
                            Text("\(Int(km)) KM").font(CRT.font(10, .bold)).foregroundStyle(CRT.green)
                                .padding(.horizontal, 3).background(CRT.background)
                        }
                        .annotationTitles(.hidden)
                    }
                    Annotation("TÚ", coordinate: me, anchor: .center) { OwnPosition() }
                        .annotationTitles(.hidden)
                }

                if let r = model.route.value {
                    MapPolyline(coordinates: [r.origin.coordinate, r.destination.coordinate], contourStyle: .geodesic)
                        .stroke(CRT.green.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    ForEach([r.origin, r.destination], id: \.code) { apt in
                        Annotation(apt.code, coordinate: apt.coordinate, anchor: .center) { AirportPin(code: apt.code) }
                            .annotationTitles(.hidden)
                    }
                }

                if showOthers {
                    ForEach(model.others) { c in
                        Annotation(c.aircraft.callsign, coordinate: c.coordinate, anchor: .center) {
                            ContactMarker(contact: c, primary: false)
                        }
                        .annotationTitles(.hidden)
                    }
                }

                if let c = model.closest, let me = model.me {
                    MapPolyline(coordinates: [me, c.coordinate])
                        .stroke(CRT.bright, style: StrokeStyle(lineWidth: 1.5, dash: [2, 5]))
                    if model.trail.count > 1 {
                        MapPolyline(coordinates: model.trail).stroke(CRT.bright, lineWidth: 3)
                    }
                    Annotation(c.aircraft.callsign, coordinate: c.coordinate, anchor: .center) {
                        ContactMarker(contact: c, primary: true, info: model.info.value)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls { MapZoomStepper() }
            .onMapCameraChange(frequency: .onEnd) { _ in
                if camera.positionedByUser { follow = false }
            }
            // ⌥-clic (o clic, si aún no hay ubicación) fija el punto de observación.
            .onTapGesture { point in
                guard model.me == nil || NSEvent.modifierFlags.contains(.option),
                      let c = proxy.convert(point, from: .local) else { return }
                model.setPoint(c)
            }
            .overlay(MapReticle().allowsHitTesting(false))
        }
    }

    /// Encuadra tu posición y el avión más cercano, salvo que hayas movido el mapa a mano.
    private func recenter() {
        guard follow, let me = model.me else { return }
        let region: MKCoordinateRegion
        if let c = model.closest?.coordinate {
            let center = CLLocationCoordinate2D(latitude: (me.latitude + c.latitude) / 2, longitude: (me.longitude + c.longitude) / 2)
            region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(
                latitudeDelta: max(abs(me.latitude - c.latitude) * 1.8, 0.04),
                longitudeDelta: max(abs(me.longitude - c.longitude) * 1.8, 0.04)))
        } else {
            region = MKCoordinateRegion(center: me, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        }
        withAnimation(.easeInOut(duration: 0.8)) { camera = .region(region) }
    }
}

// MARK: - Marcadores del mapa

/// Tu posición: retícula de puntería.
struct OwnPosition: View {
    var body: some View {
        ZStack {
            Circle().stroke(CRT.bright, lineWidth: 2).frame(width: 18, height: 18)
            Rectangle().fill(CRT.bright).frame(width: 30, height: 1.5)
            Rectangle().fill(CRT.bright).frame(width: 1.5, height: 30)
            Rectangle().fill(CRT.bright).frame(width: 5, height: 5)
        }
        .phosphor()
    }
}

/// Avión en el mapa: silueta de su tipo y su indicativo al lado.
struct ContactMarker: View {
    let contact: Contact
    let primary: Bool
    var info: AircraftInfo? = nil

    var body: some View {
        let a = contact.aircraft
        let kind = Classifier.kind(a, info: info)
        let size = primary ? kind.size * 1.25 : kind.size * 0.9
        AircraftIcon(kind: kind, heading: a.heading ?? 0, size: size, shadow: false,
                     fill: primary ? CRT.bright : CRT.background, ink: primary ? CRT.background : CRT.green,
                     lineScale: primary ? 1 : 1.6)
            .animation(.easeInOut(duration: 0.6), value: a.heading)
            .overlay(alignment: .leading) {
                Text(a.callsign.isEmpty ? a.hex.uppercased() : a.callsign)
                    .font(CRT.font(primary ? 13 : 10, .bold))
                    .foregroundStyle(primary ? CRT.background : CRT.green)
                    .padding(.horizontal, 3)
                    .background(primary ? CRT.bright : CRT.background.opacity(0.7))
                    .fixedSize()
                    .offset(x: size * 0.75, y: -size * 0.35)
            }
            .phosphor(primary ? 1.2 : 0.6)
    }
}

struct AirportPin: View {
    let code: String

    var body: some View {
        VStack(spacing: 2) {
            Text(code).font(CRT.font(12, .bold)).foregroundStyle(CRT.bright)
                .padding(.horizontal, 4)
                .background(CRT.background)
                .overlay(Rectangle().stroke(CRT.green, lineWidth: 1))
            Rectangle().stroke(CRT.bright, lineWidth: 2).frame(width: 8, height: 8)
        }
        .phosphor()
        .offset(y: -10)
    }
}

/// Esquinas y cruz central sobre el mapa, como una mira.
struct MapReticle: View {
    var body: some View {
        Canvas { ctx, size in
            let l: CGFloat = 22, inset: CGFloat = 6
            var p = Path()
            for (x, y, dx, dy) in [(inset, inset, 1.0, 1.0), (size.width - inset, inset, -1.0, 1.0),
                                   (inset, size.height - inset, 1.0, -1.0), (size.width - inset, size.height - inset, -1.0, -1.0)] {
                p.move(to: CGPoint(x: x + dx * l, y: y)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x, y: y + dy * l))
            }
            ctx.stroke(p, with: .color(CRT.green), lineWidth: 2)
        }
        .overlay(Scanlines(spacing: 3, opacity: 0.22))
    }
}

// MARK: - Barra de estado y teclas de función

struct StatusBar: View {
    @ObservedObject var model: RadarModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 10) {
                Text("RADAR ADS-B").foregroundStyle(CRT.bright)
                bar
                Text(position)
                bar
                Text("UTC \(Self.utc(ctx.date))")
                bar
                Text("SRC \(model.source?.name.uppercased() ?? "—")")
                bar
                Text("TRK \(model.contactCount)")
                bar
                if model.stale {
                    Inverse(text: "SIN DATOS", size: 15)
                } else {
                    Inverse(text: model.updatedAt == nil ? "ADQUIRIENDO" : "EN VIVO", size: 15)
                }
                Spacer(minLength: 0)
                Text(Int(ctx.date.timeIntervalSince1970) % 2 == 0 ? "█" : " ").foregroundStyle(CRT.bright)
            }
            .font(CRT.font(16, .semibold))
            .lineLimit(1)
            .phosphor()
        }
    }

    private var bar: some View { Text("│").foregroundStyle(CRT.dim) }

    private var position: String {
        guard let me = model.me else { return "POS ——" }
        let lat = String(format: "%07.4f%@", abs(me.latitude), me.latitude >= 0 ? "N" : "S")
        let lon = String(format: "%08.4f%@", abs(me.longitude), me.longitude >= 0 ? "E" : "W")
        return "POS \(lat) \(lon)"
    }

    /// Día del año y hora UTC: «307:10:08:11».
    static func utc(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.ordinality(of: .day, in: .year, for: date) ?? 0
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%03d:%02d:%02d:%02d", day, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}

struct FunctionBar: View {
    @Binding var filter: FlightUse?
    @Binding var showOthers: Bool
    let follow: Bool
    let onLocate: () -> Void
    let onFollow: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            key("1", "TODOS", active: filter == nil) { filter = nil }
            ForEach(Array(FlightUse.filterable.enumerated()), id: \.element) { i, use in
                key("\(i + 2)", use.label.uppercased(), active: filter == use) { filter = use }
            }
            Text("│").foregroundStyle(CRT.dim)
            key("R", "RESTO", active: showOthers) { showOthers.toggle() }
            key("L", "MI POSICIÓN", active: false, action: onLocate)
            key("F", "SEGUIR", active: follow, action: onFollow)
            Spacer(minLength: 0)
            Text("⌥-CLIC: FIJAR PUNTO").foregroundStyle(CRT.dim)
        }
        .font(CRT.font(14, .semibold))
        .lineLimit(1)
        .phosphor()
    }

    private func key(_ k: String, _ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text("[\(k)]")
                Text(label)
            }
            .padding(.horizontal, 4)
            .foregroundStyle(active ? CRT.background : CRT.green)
            .background(active ? CRT.green : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(k.lowercased())), modifiers: [])
    }
}

// MARK: - Lista de contactos

struct ContactList: View {
    @ObservedObject var model: RadarModel

    var body: some View {
        let rows = Array(([model.closest].compactMap { $0 } + model.others).prefix(5))
        VStack(alignment: .leading, spacing: 4) {
            line("N°", "INDICATIVO", "TIPO", "DIST", "DEMORA", "ALT", "USO").foregroundStyle(CRT.dim)
            if rows.isEmpty {
                Text(model.me == nil ? "ESPERANDO POSICIÓN…" : "SIN CONTACTOS EN RANGO").foregroundStyle(CRT.dim)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, c in
                let a = c.aircraft
                let brg = model.me.map { Geo.bearing($0, c.coordinate) } ?? 0
                line(String(format: "%02d", i + 1),
                     a.callsign.isEmpty ? a.hex.uppercased() : a.callsign,
                     a.type ?? "—",
                     String(format: "%.1f KM", c.km),
                     String(format: "%03.0f° %@", brg, Geo.compassShort[Geo.index(brg)]),
                     a.altBaro.map { "\(Int(($0 * 0.3048).rounded())) M" } ?? "—",
                     Self.code(Classifier.use(a)))
                    .foregroundStyle(i == 0 ? CRT.bright : CRT.green)
            }
        }
        .font(CRT.font(15, .semibold))
        .phosphor()
    }

    private func line(_ cols: String...) -> some View {
        let widths: [CGFloat] = [32, 104, 56, 84, 96, 76, 40]
        return HStack(spacing: 8) {
            ForEach(Array(cols.enumerated()), id: \.offset) { i, s in
                Text(s).lineLimit(1).frame(width: widths[i], alignment: .leading)
            }
        }
    }

    static func code(_ use: FlightUse) -> String {
        switch use {
        case .commercial: "COM"
        case .general: "PRV"
        case .military: "MIL"
        case .police: "POL"
        }
    }
}
