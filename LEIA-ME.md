# Garimpo

Navegador de iPhone para uso próprio, com foco em downloads e mídia. Swift, SwiftUI e WKWebView, iOS 17+.

| Pasta | O que tem |
|---|---|
| `Nucleo/` | Regras puras (endereço, mídia), testadas em Linux |
| `App/Modelos` | Abas, ligação com o WebKit, o que fica salvo |
| `App/Captura` | Script que observa vídeos e áudios da página |
| `App/Telas`, `App/Visual` | Telas, cores e animações |
| `testes/captura.cjs` | Testa o script no WebKit, no PC e sem custo |
| `ferramentas/` | Desenho do ícone |

## Gerar o app
No [Codemagic](https://codemagic.io): abrir o Garimpo, **Start new build**, branch `main`, fluxo **Garimpo para iPhone**. São 250 minutos de Mac grátis por mês. O `Garimpo.ipa` sai nos artefatos e entra no iPhone pelo Sideloadly. Se falhar, o `build.log` tem os erros.

Reserva: Actions, **App de iPhone**, Run workflow, que gasta a cota do GitHub. Nenhum dos dois roda sozinho.

## O que testar na etapa 1
1. Abrir sites e buscar pela barra (endereço, palavra, "c++").
2. Abrir várias abas, ver a grade, fechar, fechar o app e abrir de novo: as normais voltam, as privadas não.
3. Na aba privada, entrar num site, fechar todas as privadas e conferir que ele esqueceu você.
4. Em 10 sites que você usa: dar play, tocar no botão dourado e em **Copiar relatório** (canto de cima, à esquerda). O relatório não leva os links completos.

## Etapas
- [ ] 1. Abas, barra, visual, ícone e prova da captura (código escrito, falta compilar e testar)
- [ ] 2. Histórico, favoritos, bloqueios, noturno, leitura, PDF
- [ ] 3. Tocar e segurar, gerenciador de downloads
- [ ] 4. HLS com qualidade
- [ ] 5. Player
- [ ] 6. Biblioteca e cofre
- [ ] 7. Privacidade
- [ ] 8. Tradutor, QR code, gestos, teclado
- [ ] 9. Widgets e Siri
- [ ] 10. iCloud e acabamento
