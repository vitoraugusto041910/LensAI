# LensAI

Aplicativo nativo para iPhone, em SwiftUI e AVFoundation. A primeira etapa entrega visualização ao vivo, alternância entre câmeras e captura fotográfica em qualidade prioritária, salvando o arquivo original na biblioteca do Fotos.

## Estrutura

- `LensAI/App`: ciclo de vida do app.
- `LensAI/Camera`: sessão AVFoundation, captura e preview.
- `LensAI/UI`: tela da câmera.
- `project.yml`: configuração XcodeGen.
- `.github/workflows/ios-build.yml`: compilação para iPhone e publicação automática do IPA sem assinatura.

O módulo de câmera mantém a captura desacoplada da interface. Os diretórios `Vision`, `Composition` e `Analysis` serão adicionados quando a etapa de composição inteligente começar; ainda não há análise simulada nem retângulo de enquadramento.

## Compilar no macOS

Instale Xcode e XcodeGen, abra um terminal nesta pasta e execute:

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project LensAI.xcodeproj -scheme LensAI -destination 'generic/platform=iOS Simulator' build
```

Para gerar um IPA sem Mac local, faça push na branch `main` deste repositório. O GitHub Actions compila e atualiza a release `LensAI latest`; o botão de atualização no app abre essa release. Baixe `LensAI.ipa` e instale pelo Sideloadly. O IPA sai sem assinatura e deve ser assinado pelo Sideloadly com seu Apple ID. Cada atualização do código nativo ainda precisa ser reinstalada. A câmera não funciona no simulador.

## Limitações desta etapa

O seletor de fotos recentes abre o picker nativo e permite visualizar uma imagem selecionada; não altera nem salva novamente esse arquivo. O guia amarelo de composição ainda não está implementado. A captura usa o preset de foto e a prioridade de qualidade máxima exposta pelo dispositivo, sem filtros nem processamento destrutivo. A prévia e a captura acompanham as mudanças de orientação do dispositivo.
