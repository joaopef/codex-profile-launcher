# Codex Profile Launcher

Launcher independente para Windows. Abre a instalação habitual do Codex e um segundo perfil local, identificado na interface como Business. Cada perfil pode iniciar sessão na sua própria conta ChatGPT.

## Usar

1. Instala o ChatGPT para Windows pela Microsoft Store, se ainda não estiver instalado.
2. Descarrega o ZIP da [versão publicada](https://github.com/joaopef/codex-profile-launcher/releases/latest) e extrai a pasta inteira.
3. Abre `Abrir-Codex.exe`. Escolhe **Plus** (`Alt+P`) para o perfil habitual ou **Business** (`Alt+B`) para o segundo perfil.

Na barra de tarefas, o Plus usa o ícone original e o Business aparece num grupo separado com um **B âmbar**. O auxiliar `BusinessIcon.exe` mantém o ícone nas janelas do Business e termina quando esse perfil sai. Para abrir o Business diretamente, usa `Abrir-Codex.exe --business`.

O segundo perfil guarda os seus dados em `%LOCALAPPDATA%\CodexProfileLauncher\pilot`. A opção **Copiar chats** permite ler conversas locais ou um export do ChatGPT e guardar as selecionadas em Markdown para anexar a um chat novo. Os ficheiros exportados ficam na pasta que escolheres.

O launcher está em fase piloto. A sessão, as conversas e os dados do Electron têm caminhos próprios no segundo perfil. Algumas integrações do Windows e os logs da aplicação podem usar caminhos comuns. O funcionamento pode mudar com atualizações do Codex.

## Atualizar e verificar

Guarda o trabalho, sai da janela Business com **Ctrl+Q** e fecha o launcher. Extrai a nova versão para uma pasta própria e abre o Business pelo novo executável. O launcher reutiliza o perfil existente. Para reverter, sai do Business e abre a versão anterior.

O perfil Business usa o alias oficial `chatgpt-desktop.exe` para preservar a identidade da Microsoft Store de que o Skydive precisa. Com o Business aberto, executa `./app/Invoke-CodexPilot.ps1 -Action Status` no Windows PowerShell a partir da pasta extraída. O campo `StoreIdentity` deve indicar `True`.

Se o Windows pedir repetidamente para concluir a configuração da sandbox, consulta o [guia de compatibilidade MXC](https://learn.chatgpt.com/docs/windows/windows-sandbox#mxc-compatibility). Em computadores compatíveis, se as políticas do teu espaço de trabalho o permitirem, podes definir `prefer_mxc = true` na secção `[features]` de `%LOCALAPPDATA%\CodexProfileLauncher\pilot\codex-home\config.toml`. Guarda uma cópia antes de editar e reinicia o Business. Esta preferência é opcional e local a cada perfil.

## Compilar

Executa `./Build.ps1` no PowerShell em Windows. O script usa o compilador .NET Framework já incluído no Windows e cria o executável e o ZIP em `dist`.

## Licença

[MIT](LICENSE)
