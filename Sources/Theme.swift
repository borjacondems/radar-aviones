import AppKit
import CoreImage
import MapKit
import SwiftUI

// Estética de terminal de fósforo verde (CRT): todo monocromo, monoespaciado y en mayúsculas.

enum CRT {
    static let bright = Color(hex: 0x7dffa0)
    static let green = Color(hex: 0x3ee874)
    static let dim = Color(hex: 0x1e8f45)
    static let faint = Color(hex: 0x0f4522)
    static let background = Color(hex: 0x020a05)

    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Halo de fósforo alrededor del texto y las líneas.
extension View {
    func phosphor(_ strength: Double = 1) -> some View {
        shadow(color: CRT.green.opacity(0.55 * strength), radius: 2.5)
            .shadow(color: CRT.green.opacity(0.22 * strength), radius: 9)
    }
}

/// Recuadro con el título incrustado en el borde superior.
struct TerminalPanel<Content: View>: View {
    let title: String
    var trailing: String? = nil
    /// true: ocupa todo el alto disponible (el mapa); false: se ajusta al contenido.
    var fill = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 14)
            .padding(.top, 18)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
            .overlay(Rectangle().strokeBorder(CRT.green, lineWidth: 2).phosphor(0.8))
            .overlay(alignment: .topLeading) {
                HStack(spacing: 10) {
                    Text(title).foregroundStyle(CRT.bright)
                    if let trailing { Text(trailing).foregroundStyle(CRT.green) }
                }
                .font(CRT.font(14, .bold))
                .lineLimit(1)
                .padding(.horizontal, 7)
                .background(CRT.background)
                .phosphor()
                .offset(x: 16, y: -10)
            }
    }
}

/// Texto en vídeo inverso (negro sobre verde), como los avisos de la consola.
struct Inverse: View {
    let text: String
    var size: CGFloat = 14

    var body: some View {
        Text(text)
            .font(CRT.font(size, .bold))
            .foregroundStyle(CRT.background)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(CRT.green)
            .phosphor(0.8)
    }
}

/// Fila de datos «ETIQUETA ······ VALOR UNIDAD».
struct DataRow: View {
    let label: String
    let value: String
    var unit = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).foregroundStyle(CRT.dim)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(CRT.bright).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(unit).foregroundStyle(CRT.dim).frame(width: 64, alignment: .leading)
        }
        .font(CRT.font(17, .semibold))
        .phosphor()
    }
}

/// Líneas de barrido horizontales del monitor.
struct Scanlines: View {
    var spacing: CGFloat = 3
    var opacity = 0.32

    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(opacity)))
                y += spacing
            }
        }
        .allowsHitTesting(false)
    }
}

/// Oscurece los bordes, como el cristal curvo de un tubo.
struct Vignette: View {
    var body: some View {
        GeometryReader { geo in
            RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center,
                           startRadius: min(geo.size.width, geo.size.height) * 0.45,
                           endRadius: max(geo.size.width, geo.size.height) * 0.8)
        }
        .allowsHitTesting(false)
    }
}

/// Configura la ventana (sin barra de título visible, fondo negro) y tiñe de verde fósforo el mapa de MapKit.
/// El mapa de SwiftUI es un MKMapView por dentro: le aplicamos filtros de Core Image a su capa.
struct WindowStyler: NSViewRepresentable {
    var onWindow: ((NSWindow) -> Void)? = nil

    func makeNSView(context: Context) -> StylerView {
        let v = StylerView()
        v.onWindow = onWindow
        return v
    }

    func updateNSView(_ nsView: StylerView, context: Context) {
        nsView.tintMaps()
    }

    final class StylerView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        private var configured = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !configured else { return }
            configured = true
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.backgroundColor = NSColor(red: 0.008, green: 0.04, blue: 0.02, alpha: 1)
            window.appearance = NSAppearance(named: .darkAqua)
            for delay in [0.3, 1.0, 3.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.tintMaps() }
            }
            onWindow?(window)
        }

        func tintMaps() {
            guard let root = window?.contentView else { return }
            for map in Self.mapViews(in: root) where map.contentFilters.isEmpty {
                map.wantsLayer = true
                map.layerUsesCoreImageFilters = true
                // Curva de tonos: el fondo del mapa oscuro queda casi negro y solo se iluminan
                // calles, costas y rótulos, que luego se tiñen de verde fósforo.
                let gray = CIFilter(name: "CIColorControls")!
                gray.setValue(0.0, forKey: kCIInputSaturationKey)
                let curve = CIFilter(name: "CIToneCurve")!
                for (i, p) in [(0.0, 0.0), (0.4, 0.03), (0.5, 0.4), (0.65, 0.85), (1.0, 1.0)].enumerated() {
                    curve.setValue(CIVector(x: p.0, y: p.1), forKey: "inputPoint\(i)")
                }
                let mono = CIFilter(name: "CIColorMonochrome")!
                mono.setValue(CIColor(red: 0.25, green: 1, blue: 0.48), forKey: kCIInputColorKey)
                mono.setValue(1.0, forKey: kCIInputIntensityKey)
                map.contentFilters = [gray, curve, mono]
            }
        }

        static func mapViews(in view: NSView) -> [MKMapView] {
            var found: [MKMapView] = []
            if let map = view as? MKMapView { found.append(map) }
            for sub in view.subviews { found += mapViews(in: sub) }
            return found
        }
    }
}
