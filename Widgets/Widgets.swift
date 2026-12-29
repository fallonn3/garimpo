import SwiftUI
import WidgetKit

/// Botões do Garimpo na tela inicial e na tela de bloqueio. Só abrem o app no lugar certo: não leem dado nenhum.
@main
struct Widgets: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "garimpo.acoes", provider: Fonte()) { _ in Quadro().containerBackground(fundo, for: .widget) }
            .configurationDisplayName("Garimpo")
            .description("Buscar, aba privada, downloads e QR code.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

private let fundo = Color(red: 11 / 255, green: 18 / 255, blue: 20 / 255)
private let campo = Color(red: 29 / 255, green: 43 / 255, blue: 47 / 255)
private let ouro = Color(red: 242 / 255, green: 193 / 255, blue: 78 / 255)

private struct Agora: TimelineEntry { let date = Date() }

private struct Fonte: TimelineProvider {
    func placeholder(in context: Context) -> Agora { Agora() }
    func getSnapshot(in context: Context, completion: @escaping (Agora) -> Void) { completion(Agora()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Agora>) -> Void) { completion(Timeline(entries: [Agora()], policy: .never)) }
}

private struct Quadro: View {
    @Environment(\.widgetFamily) private var tamanho

    var body: some View {
        switch tamanho {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "magnifyingglass").font(.title2.bold())
            }
            .widgetURL(URL(string: "garimpo://busca"))
        case .systemSmall:
            VStack(alignment: .leading) {
                Text("Garimpo").font(.system(.headline, design: .rounded).bold()).foregroundStyle(ouro)
                Spacer()
                Label("Buscar", systemImage: "magnifyingglass").font(.subheadline.bold()).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44).background(campo, in: Capsule())
            }
            .widgetURL(URL(string: "garimpo://busca"))
        default:
            VStack(spacing: 12) {
                Link(destination: URL(string: "garimpo://busca")!) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(ouro)
                        Text("Buscar ou digitar endereço").foregroundStyle(.white.opacity(0.7))
                        Spacer()
                    }
                    .font(.subheadline).padding(.horizontal, 16).frame(maxHeight: .infinity).background(campo, in: Capsule())
                }
                HStack(spacing: 12) {
                    botao("eye.slash.fill", "Privada", "privada")
                    botao("arrow.down.circle.fill", "Downloads", "downloads")
                    botao("qrcode.viewfinder", "QR code", "qr")
                }
            }
        }
    }

    private func botao(_ icone: String, _ nome: String, _ vai: String) -> some View {
        Link(destination: URL(string: "garimpo://\(vai)")!) {
            VStack(spacing: 4) {
                Image(systemName: icone).font(.title3).foregroundStyle(ouro)
                Text(nome).font(.caption2.weight(.semibold)).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(campo, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}
