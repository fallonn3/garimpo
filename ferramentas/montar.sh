#!/bin/bash
# Monta o Garimpo.ipa num Mac, sem assinatura (o Sideloadly assina depois).
# Usado pelo Codemagic e pelo GitHub Actions. Uso: bash ferramentas/montar.sh <número do build>
set -euo pipefail
NUMERO="${1:-1}"

xcodebuild -version
command -v xcodegen > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen
xcodegen generate

# ContinueBuildingAfterErrors: mostra todos os erros de uma vez, para não gastar um build por erro
if ! xcodebuild -project Garimpo.xcodeproj -scheme Garimpo -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  -IDEBuildingContinueBuildingAfterErrors=YES CURRENT_PROJECT_VERSION="$NUMERO" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build > build.log 2>&1; then
  echo "===== ERROS (copie daqui para baixo) ====="
  grep -E 'error:|^ld: |Undefined symbols|referenced from' build.log | sort -u || true
  tail -30 build.log
  exit 1
fi
grep -E 'warning:' build.log | sort -u || true

APP=build/Build/Products/Release-iphoneos/Garimpo.app
for f in captura.js pagina.js PlugIns/GarimpoWidgets.appex/GarimpoWidgets; do test -f "$APP/$f" || { echo "error: $f ficou fora do pacote"; exit 1; }; done
if nm -u "$APP/Garimpo" | grep '6WebKitE'; then echo "error: usa função do WebKit que só existe no iOS 26"; exit 1; fi
if otool -L "$APP/Garimpo" | grep swiftWebKit | grep -v weak; then echo "error: libswiftWebKit obrigatória"; exit 1; fi
rm -rf Payload Garimpo.ipa
mkdir Payload
cp -R "$APP" Payload/
zip -qry Garimpo.ipa Payload
echo "Pronto: Garimpo.ipa, build $NUMERO"
