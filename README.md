# Codex Profile Launcher

Launcher independente para Windows. Abre a instalação habitual do Codex e um segundo perfil local, identificado na interface como Business. Cada perfil pode iniciar sessão na sua própria conta ChatGPT.

## Usar

1. Instala o ChatGPT para Windows pela Microsoft Store, se ainda não estiver instalado.
2. Descarrega o ZIP da [versão publicada](https://github.com/joaopef/codex-profile-launcher/releases/latest) e extrai a pasta inteira.
3. Abre `Abrir-Codex.exe`. Usa **Plus** para o perfil habitual ou **Business** para o segundo perfil.

O segundo perfil guarda os seus dados em `%LOCALAPPDATA%\CodexProfileLauncher\pilot`. A opção **Copiar chats** permite ler conversas locais ou um export do ChatGPT e guardar as selecionadas em Markdown para anexar a um chat novo. Os ficheiros exportados ficam na pasta que escolheres.

O launcher está em fase piloto. A sessão, as conversas e os dados do Electron têm caminhos próprios no segundo perfil. Algumas integrações do Windows e os logs da aplicação podem usar caminhos comuns. O funcionamento pode mudar com atualizações do Codex.

## Compilar

Executa `./Build.ps1` no PowerShell em Windows. O script usa o compilador .NET Framework já incluído no Windows e cria o executável e o ZIP em `dist`.

## Licença

[MIT](LICENSE)
