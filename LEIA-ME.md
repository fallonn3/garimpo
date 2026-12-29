# Garimpo

Navegador de iPhone para uso próprio, com foco em downloads e mídia. Swift, SwiftUI e WKWebView, iOS 17+.

| Pasta | O que tem |
|---|---|
| `Nucleo/` | Regras puras (endereço, mídia, HLS, filtros, legendas), testadas em Linux |
| `App/Modelos` | Abas, ligação com o WebKit, o que fica salvo |
| `App/Captura` | Scripts da página: captura, noturno, leitura e tradução |
| `App/Telas`, `App/Visual` | Telas, cores e animações |
| `App/Downloads`, `App/Player`, `App/Cofre` | Gerenciador, HLS para MP4, player, arquivos criptografados |
| `Widgets/`, `App/Atalhos` | Widget, Siri e app Atalhos |
| `testes/*.cjs`, `TestesTela/` | Testes dos scripts no PC e do app no simulador |
| `ferramentas/` | Desenho do ícone |

## Gerar o app
Actions, **App de iPhone**, Run workflow. O repositório é público, então não gasta a cota. Só roda na mão. O `Garimpo.ipa` sai nos artefatos e entra no iPhone pelo Sideloadly.

Reserva: Codemagic, com o `codemagic.yaml`.

## O que testar no iPhone
1. Segurar o dedo num vídeo, numa foto e num link: baixar e copiar o link real.
2. Baixar um vídeo de site em MP4 e outro em "Dentro do Garimpo"; pausar, sair do app e voltar.
3. Player: PiP, tela apagada, controles da tela de bloqueio, legenda .srt.
4. Biblioteca: pastas, importar, AirDrop, salvar em Fotos. Cofre com Face ID.
5. Bloqueio de anúncios nos sites do dia a dia; modo noturno, leitura e tradução.
6. Travas do app e das abas privadas, inclusive na lista de apps recentes.
7. QR code, widget e Siri.
8. Em 10 sites, dar play, tocar no botão dourado e em **Copiar relatório**. Ele não leva os links completos.

9. Mira: segurar o botão dourado (ou menu) e tocar em fotos e vídeos difíceis. Galeria: Mídias da página, Fotos.
10. Live: assistir, copiar o link real e gravar; parar em Downloads.

## Limites conhecidos
- Gravar live precisa do app aberto na tela. Live em WebRTC não tem link nem grava.
- Vídeo com DRM não baixa, e não há extrator para o YouTube.
- DASH (.mpd) não toca nem baixa. HLS com AES-128 fica só dentro do app.
- MP4 a partir de HLS precisa do app aberto; se sair, continua quando voltar.
- Vídeo do cofre para de tocar ao sair do app. Legenda de arquivo não aparece no PiP.
- Sem iCloud (o app entra pelo Sideloadly): use a cópia de segurança nos Ajustes.
- Sem VPN própria: precisaria de servidor pago. Um app de VPN no iPhone já cobre o Garimpo.
- Tradução no aparelho pede iOS 18; no 17 abre pelo Google Tradutor.
