import AppKit
import CoreLocation
import SwiftUI

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        // `RadarAviones --make-icon salida.png` dibuja el icono de la app (lo usa build.sh).
        if let i = args.firstIndex(of: "--make-icon"), i + 1 < args.count {
            MainActor.assumeIsolated { AppIconView.render(to: args[i + 1]) }
            return
        }
        // `RadarAviones --snapshot salida.png lat lon`: consulta los datos reales y dibuja el panel (para pruebas).
        if let i = args.firstIndex(of: "--snapshot"), i + 3 < args.count,
           let lat = Double(args[i + 2]), let lon = Double(args[i + 3]) {
            MainActor.assumeIsolated { Snapshot.run(to: args[i + 1], lat: lat, lon: lon) }
            return
        }
        // RADAR_SHOT=salida.png RADAR_POINT=lat,lon: abre la app en ese punto, captura su ventana y sale (para pruebas).
        let env = ProcessInfo.processInfo.environment
        if let out = env["RADAR_SHOT"], let p = env["RADAR_POINT"]?.split(separator: ",").compactMap({ Double($0) }), p.count == 2 {
            WindowShot.output = out
            WindowShot.point = CLLocationCoordinate2D(latitude: p[0], longitude: p[1])
        }
        RadarApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidFinishLaunching(_ notification: Notification) {
        WindowShot.scheduleCapture()
    }
}

struct RadarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Radar de aviones", id: "main") {
            ContentView()
                .frame(minWidth: 1380, minHeight: 800)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1400, height: 880)
    }
}

/// Modo de prueba: captura la propia ventana (una app puede capturar sus ventanas sin permisos).
enum WindowShot {
    static var point: CLLocationCoordinate2D?
    static var output: String?

    /// Da tiempo a que lleguen datos, ruta y foto; luego captura la ventana principal y cierra la app.
    static func scheduleCapture() {
        guard let output else { return }
        func mainWindow() -> NSWindow? { NSApp.windows.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            NSApp.activate(ignoringOtherApps: true)
            mainWindow()?.setContentSize(NSSize(width: 1400, height: 880))
            mainWindow()?.makeKeyAndOrderFront(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) {
            let w = mainWindow()
            let ok = w.map { capture($0, to: output) } ?? false
            let log = "ventanas: \(NSApp.windows.count) · principal: \(w.map { "\($0.frame)" } ?? "ninguna") · captura: \(ok)\n"
            try? log.write(toFile: output + ".log", atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ window: NSWindow, to path: String) -> Bool {
        // CGWindowListCreateImage está marcada como obsoleta en el SDK, pero sigue funcionando.
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let sym = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return false }
        let create = unsafeBitCast(sym, to: Fn.self)
        // kCGWindowListOptionIncludingWindow = 1 << 3, kCGWindowImageBoundsIgnoreFraming = 1 << 0
        guard let image = create(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0)?.takeRetainedValue(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}

/// Icono: avión sobre una pantalla de radar de fósforo verde.
struct AppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(RadialGradient(colors: [Color(hex: 0x06210f), CRT.background], center: .center, startRadius: 40, endRadius: 520))
                .frame(width: 824, height: 824)
            Group {
                ForEach([180, 300, 420], id: \.self) { r in
                    Circle().stroke(CRT.green.opacity(0.55), lineWidth: 6)
                        .frame(width: CGFloat(r) * 2 - 120, height: CGFloat(r) * 2 - 120)
                }
                Rectangle().fill(CRT.green.opacity(0.4)).frame(width: 4, height: 700)
                Rectangle().fill(CRT.green.opacity(0.4)).frame(width: 700, height: 4)
                AircraftIcon(kind: .narrow, heading: 45, size: 470, shadow: false,
                             fill: CRT.bright, ink: CRT.background, lineScale: 0.6)
            }
            .shadow(color: CRT.green.opacity(0.8), radius: 14)
            Scanlines(spacing: 12, opacity: 0.35)
                .frame(width: 824, height: 824)
                .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .stroke(CRT.green.opacity(0.6), lineWidth: 8)
                .frame(width: 824, height: 824)
        }
        .frame(width: 1024, height: 1024)
    }

    @MainActor static func render(to path: String) {
        let renderer = ImageRenderer(content: AppIconView())
        renderer.scale = 1
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            fputs("No se pudo generar el icono\n", stderr)
            exit(1)
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
