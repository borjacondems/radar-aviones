import CoreLocation
import SwiftUI

private let es = Locale(identifier: "es_ES")
private func num(_ v: Double) -> String { Int(v.rounded()).formatted(.number.locale(es)) }

/// Columna derecha: ficha del avión más cercano, en recuadros de terminal.
struct InfoPanel: View {
    @ObservedObject var model: RadarModel
    var onRetry: () -> Void
    /// ImageRenderer no dibuja ScrollView; el modo --snapshot lo desactiva.
    var scrolls = true

    var body: some View {
        if scrolls {
            ScrollView(showsIndicators: false) { column }
        } else {
            column
        }
    }

    private var column: some View {
        VStack(spacing: 22) { content }
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    @ViewBuilder private var content: some View {
        if model.needsPoint {
            TerminalPanel(title: "OBJETIVO") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("SIN POSICIÓN. ⌥-CLIC EN EL MAPA PARA FIJAR UN PUNTO DE OBSERVACIÓN.")
                    Button(action: onRetry) { Inverse(text: "[ REINTENTAR ]") }.buttonStyle(.plain)
                }
                .font(CRT.font(15, .semibold))
                .phosphor()
            }
        } else if let c = model.closest, let me = model.me {
            Card(contact: c, me: me, route: model.route, info: model.info, photo: model.photo)
        } else {
            TerminalPanel(title: "OBJETIVO") {
                let kind = model.useFilter.map { " \($0.singular.uppercased())" } ?? ""
                Text(model.me == nil ? "ADQUIRIENDO POSICIÓN…" : "NINGÚN AVIÓN\(kind) EN VUELO EN RANGO. EXPLORANDO…")
                    .font(CRT.font(15, .semibold))
                    .phosphor()
            }
        }
    }
}

private struct Card: View {
    let contact: Contact
    let me: CLLocationCoordinate2D
    let route: Lookup<FlightRoute>
    let info: Lookup<AircraftInfo>
    let photo: Lookup<Photo>

    private var a: Aircraft { contact.aircraft }

    var body: some View {
        target
        routePanel
        lineOfSight
        state
        airframe
    }

    private var target: some View {
        TerminalPanel(title: "OBJETIVO", trailing: "MÁS CERCANO") {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(route.value?.callsignIata ?? (a.callsign.isEmpty ? a.hex.uppercased() : a.callsign))
                        .font(CRT.font(40, .bold))
                        .foregroundStyle(CRT.bright)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .layoutPriority(1)
                    Spacer(minLength: 8)
                    UseBadge(use: Classifier.use(a, info: info.value, hasAirline: route.value?.airline != nil), size: 15)
                }
                HStack {
                    Text((route.value?.airline?.name ?? "OPERADOR DESCONOCIDO").uppercased())
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text("ICAO \(a.hex.uppercased())").foregroundStyle(CRT.dim)
                }
                .font(CRT.font(15, .semibold))
            }
            .phosphor()
        }
    }

    private var routePanel: some View {
        TerminalPanel(title: "RUTA") {
            Group {
                if let r = route.value {
                    HStack(alignment: .top, spacing: 10) {
                        airport(r.origin, alignment: .leading)
                        VStack {
                            Spacer(minLength: 0)
                            HStack(spacing: 0) {
                                Rectangle().fill(CRT.green).frame(height: 2)
                                Image(systemName: "arrowtriangle.right.fill").font(.system(size: 12)).foregroundStyle(CRT.green)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(height: 36)
                        airport(r.destination, alignment: .trailing)
                    }
                } else {
                    Text(route.isLoading ? "BUSCANDO RUTA…" : "RUTA DESCONOCIDA")
                        .font(CRT.font(16, .semibold))
                        .foregroundStyle(CRT.dim)
                }
            }
            .phosphor()
        }
    }

    private func airport(_ apt: FlightRoute.Airport, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(apt.code).font(CRT.font(32, .bold)).foregroundStyle(CRT.bright)
            Text((apt.municipality ?? "").uppercased()).font(CRT.font(12, .semibold)).foregroundStyle(CRT.dim)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
        }
        .frame(maxWidth: 140, alignment: alignment == .leading ? .leading : .trailing)
    }

    private var lineOfSight: some View {
        let brg = Geo.bearing(me, contact.coordinate)
        let idx = Geo.index(brg)
        let elev = a.altBaro.map { Geo.elevation(km: contact.km, altitudeM: $0 * 0.3048) }
        return TerminalPanel(title: "LÍNEA DE VISTA") {
            HStack(spacing: 16) {
                Scope(bearing: brg, fraction: contact.km / (Double(RadarModel.searchNM) * 1.852))
                    .frame(width: 104, height: 104)
                VStack(spacing: 6) {
                    DataRow(label: "DIST", value: String(format: "%.1f", contact.km).replacingOccurrences(of: ".", with: ","), unit: "KM")
                    DataRow(label: "DEMORA", value: String(format: "%03.0f°", brg), unit: Geo.compassShort[idx])
                    DataRow(label: "ELEV", value: elev.map { "+\(num(max(0, $0)))°" } ?? "—")
                    Text("MIRA AL \(Geo.compass[idx].uppercased())")
                        .font(CRT.font(12, .semibold))
                        .foregroundStyle(CRT.dim)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var state: some View {
        let vr = a.verticalRate
        let vertical: (String, String) = {
            guard let vr else { return ("—", "") }
            if abs(vr) < 200 { return ("NIVELADO", "") }
            return ((vr > 0 ? "+" : "−") + num(abs(vr) * 0.3048), "M/MIN")
        }()
        return TerminalPanel(title: "VECTOR DE ESTADO") {
            VStack(spacing: 5) {
                DataRow(label: "ALT", value: a.altBaro.map { "\(num($0)) FT  \(num($0 * 0.3048))" } ?? "—", unit: "M")
                DataRow(label: "VEL", value: a.groundSpeed.map { "\(num($0)) KT  \(num($0 * 1.852))" } ?? "—", unit: "KM/H")
                DataRow(label: "RUMBO", value: a.track.map { String(format: "%03.0f°", $0) } ?? "—",
                        unit: a.track.map { Geo.compassShort[Geo.index($0)] } ?? "")
                DataRow(label: "V/S", value: vertical.0, unit: vertical.1)
                DataRow(label: "SQUAWK", value: a.squawk ?? "—")
            }
        }
    }

    private var airframe: some View {
        let i = info.value
        let kind = Classifier.kind(a, info: i)
        let model = i.map { "\($0.manufacturer ?? "") \($0.type ?? "")".trimmingCharacters(in: .whitespaces) } ?? (a.desc ?? a.type ?? "Modelo desconocido")
        let details = [a.registration ?? i?.registration, i?.registeredOwner].compactMap { $0 }
        return TerminalPanel(title: "AERONAVE") {
            HStack(alignment: .top, spacing: 14) {
                AircraftIcon(kind: kind, size: 44, shadow: false, fill: CRT.background, ink: CRT.bright, lineScale: 1.6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.uppercased()).foregroundStyle(CRT.bright).fixedSize(horizontal: false, vertical: true)
                    Text(kind.label.uppercased()).foregroundStyle(CRT.green)
                    if !details.isEmpty {
                        Text(details.joined(separator: " · ").uppercased()).foregroundStyle(CRT.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(CRT.font(15, .semibold))
            }
            .phosphor()
        }
    }
}

/// Mini pantalla de radar: anillos, marcas cada 30° y el eco del avión en su demora.
private struct Scope: View {
    let bearing: Double
    let fraction: Double

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 - 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)) }
            func point(_ deg: Double, _ radius: CGFloat) -> CGPoint {
                let a = CGFloat((deg - 90) * .pi / 180)
                return CGPoint(x: c.x + cos(a) * radius, y: c.y + sin(a) * radius)
            }
            ctx.stroke(circle(r), with: .color(CRT.green), lineWidth: 2)
            for f in [0.66, 0.33] { ctx.stroke(circle(r * f), with: .color(CRT.dim), lineWidth: 1) }
            var ticks = Path()
            for deg in stride(from: 0.0, to: 360, by: 30) {
                ticks.move(to: point(deg, r * 0.86)); ticks.addLine(to: point(deg, r))
            }
            ctx.stroke(ticks, with: .color(CRT.green), lineWidth: 1.5)
            var sweep = Path()
            sweep.move(to: c); sweep.addLine(to: point(bearing, r))
            ctx.stroke(sweep, with: .color(CRT.green.opacity(0.75)), lineWidth: 1.5)
            let blip = point(bearing, r * min(max(fraction, 0.06), 1))
            ctx.fill(Path(ellipseIn: CGRect(x: blip.x - 4.5, y: blip.y - 4.5, width: 9, height: 9)), with: .color(CRT.bright))
            ctx.fill(Path(CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)), with: .color(CRT.bright))
            ctx.draw(Text("N").font(CRT.font(10, .bold)).foregroundStyle(CRT.bright), at: CGPoint(x: c.x, y: c.y - r + 15))
        }
        .phosphor()
    }
}

struct PhotoView: View {
    let photo: Lookup<Photo>
    let alt: String

    var body: some View {
        switch photo {
        case .loading:
            placeholder(loading: true)
        case .loaded(nil):
            placeholder(loading: false)
        case .loaded(let p?):
            VStack(alignment: .leading, spacing: 6) {
                AsyncImage(url: p.url) { phase in
                    switch phase {
                    case .success(let image):
                        // El hueco fija el tamaño y la foto lo rellena por encima: una foto con
                        // .fill dentro del flujo de la vista ensancharía todo el panel.
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay {
                                // Monocromo verde, como una imagen en el monitor.
                                image.resizable().scaledToFill()
                                    .grayscale(1)
                                    .contrast(1.25)
                                    .colorMultiply(CRT.bright)
                            }
                            .clipped()
                            .overlay(Scanlines(spacing: 3, opacity: 0.35))
                            .overlay(Rectangle().stroke(CRT.dim, lineWidth: 1))
                            .accessibilityLabel("Foto de \(alt)")
                    case .failure:
                        placeholder(loading: false)
                    default:
                        placeholder(loading: true)
                    }
                }
                Group {
                    if let article = p.modelArticle {
                        Text(referenceCaption(article: article, link: p.link))
                    } else if let by = p.photographer, let link = p.link {
                        Link("© \(by.uppercased()) / PLANESPOTTERS.NET", destination: link)
                    }
                }
                .font(CRT.font(11, .semibold))
                .foregroundStyle(CRT.dim)
                .tint(CRT.green)
            }
        }
    }

    /// «IMAGEN DE REFERENCIA DEL MODELO, NO DE ESTE AVIÓN · WIKIPEDIA: EUROCOPTER EC135», con el artículo enlazado.
    private func referenceCaption(article: String, link: URL?) -> AttributedString {
        var text = AttributedString("IMAGEN DE REFERENCIA DEL MODELO, NO DE ESTE AVIÓN · ")
        var source = AttributedString("WIKIPEDIA: \(article.uppercased())")
        source.link = link
        text.append(source)
        return text
    }

    private func placeholder(loading: Bool) -> some View {
        VStack(spacing: 10) {
            Text(loading ? "▒▒ BUSCANDO IMAGEN… ▒▒" : "SIN IMAGEN DISPONIBLE")
                .font(CRT.font(15, .semibold))
                .foregroundStyle(loading ? CRT.green : CRT.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(Rectangle().strokeBorder(CRT.dim, style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
        .phosphor(0.6)
    }
}
