# LensAI

Aplicativo nativo para iPhone, em SwiftUI e AVFoundation. A primeira etapa entrega visualização ao vivo, alternância entre câmeras e captura fotográfica em qualidade prioritária, salvando o arquivo original na biblioteca do Fotos.

## Estrutura

- `LensAI/App`: ciclo de vida do app.
- `LensAI/Camera`: sessão AVFoundation, captura e preview.
- `LensAI/UI`: câmera e camada de interface OTA em `WKWebView` sobre a prévia nativa.
- `project.yml`: configuração XcodeGen.
- `.github/workflows/ios-build.yml`: compilação para iPhone e publicação automática do IPA sem assinatura.

O módulo de câmera mantém a captura e a análise Vision desacopladas da interface. O app procura uma interface HTML atualizada na release `lensai-latest`, salva a cópia no diretório Application Support e a recarrega sem abrir o GitHub. O bundle contém uma versão embutida para funcionar offline. Alterações na interface e nas regras JavaScript de composição podem chegar por OTA; mudanças no código Swift de câmera ou Vision ainda exigem instalar um novo IPA.

## Compilar no macOS

Instale Xcode e XcodeGen, abra um terminal nesta pasta e execute:

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project LensAI.xcodeproj -scheme LensAI -destination 'generic/platform=iOS Simulator' build
```

Para gerar um IPA sem Mac local, faça push na branch `main` deste repositório. O GitHub Actions compila e atualiza a release `LensAI latest` com o IPA e a interface OTA. O botão de atualização verifica, baixa e recarrega a interface sem sair do app. O IPA sai sem assinatura e deve ser assinado pelo Sideloadly com seu Apple ID. A câmera não funciona no simulador.

## Limitações desta etapa

O seletor de fotos usa o picker nativo e abre uma prévia da imagem escolhida, sem alterá-la. A composição usa detecção local de pessoas e saliência do Vision; as regras que posicionam o guia ficam na interface OTA. A captura usa o preset de foto e a prioridade de qualidade máxima exposta pelo dispositivo, sem filtros nem processamento destrutivo. A prévia e a captura acompanham as mudanças de orientação do dispositivo.
