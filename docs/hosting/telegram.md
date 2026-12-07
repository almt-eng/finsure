# Bot do Telegram

O bot deixa cada pessoa da família anotar gastos e conversar com o assistente pelo Telegram, sem abrir o app:

- **"gastei 52,90 no mercado"** ou **"uber 23"** anota um gasto de hoje. O bot escolhe a conta e a categoria e responde com um resumo e os botões **Ok**, **Categoria** e **Desfazer**. Use "ontem" ou uma data (03/12) para outro dia, e "recebi 3.200 salário" para uma entrada.
- **Foto de comprovante** (ou PDF): o Claude lê o valor, o estabelecimento, a data e a categoria e anota do mesmo jeito.
- **Perguntas** ("quanto ainda posso gastar este mês?", "o que vence esta semana?") vão para o assistente, que responde no chat.
- **/hoje**, **/mes**, **/lembrete 21:00** (lembrete diário se nada foi anotado), **/ajuda**, **/desvincular**.

Ele roda dentro do app que já existe (web + worker), então não precisa de serviço novo no Railway. É um recurso em prévia: cada pessoa precisa ligar **Configurações → Preferências → Recursos em prévia** para ver a página e usar o bot.

## 1. Criar o bot no BotFather

1. No Telegram, abra [@BotFather](https://t.me/BotFather) e mande `/newbot`.
2. Escolha o nome (ex.: "Fôlego") e um username terminado em `bot` (ex.: `folego_familia_bot`).
3. O BotFather responde com o **token** (algo como `123456:ABC...`). Guarde: ele vai para o Railway e para mais nenhum lugar. Não cole em chats nem em issues.
4. Opcional, mas recomendado:
   - `/setcommands`, escolha o bot e cole:
     ```
     hoje - Gastos de hoje
     mes - O mês até agora
     lembrete - Lembrete diário (ex.: /lembrete 21:00)
     ajuda - Como usar
     desvincular - Desvincular este chat
     ```
   - `/setjoingroups` → **Disable**, para ninguém adicionar o bot em grupos (ele só responde em conversas privadas).

## 2. Variáveis no Railway

Defina nos serviços **web** e **worker** (os dois precisam das mesmas):

| Variável | Valor |
|---|---|
| `TELEGRAM_BOT_TOKEN` | o token do BotFather |
| `TELEGRAM_WEBHOOK_SECRET` | um segredo aleatório só com letras, números, `_` e `-` (ex.: gere com `openssl rand -hex 32`) |
| `TELEGRAM_BOT_USERNAME` | opcional: o username do bot sem `@`; sem ela o app pergunta ao Telegram |
| `APP_DOMAIN` | já deve existir: `web-production-ef45b4a0.up.railway.app` |

O segredo protege o webhook: o Telegram manda ele em cada requisição (cabeçalho `X-Telegram-Bot-Api-Secret-Token`) e o app recusa qualquer coisa sem ele.

O Railway faz um novo deploy ao salvar as variáveis. A migração da tabela `telegram_links` roda sozinha no deploy.

## 3. Registrar o webhook

Depois do deploy, uma vez só (e de novo se o domínio mudar). Qualquer um dos dois:

- **Pelo app:** Configurações → Telegram → **Registrar webhook** (aparece para administradores).
- **Pelo terminal:** `railway run bin/rails telegram:set_webhook` no serviço web. Para conferir: `bin/rails telegram:webhook_info`.

## 4. Vincular cada pessoa

Cada pessoa faz isso no próprio login:

1. Ligar **Recursos em prévia** em Configurações → Preferências.
2. Abrir **Configurações → Telegram** e tocar em **Gerar link**.
3. Tocar em **Abrir no Telegram** e depois em **Iniciar**. (Ou mandar para o bot a mensagem `/start ...` mostrada na página.)

O código vale uma vez e expira em 15 minutos. Cada conta do Telegram fica ligada a uma única pessoa, e tudo o que o bot faz é como essa pessoa, na família dela e só nas contas em que ela pode escrever.

Na mesma página dá para escolher o **horário do lembrete diário** e a **conta padrão** dos gastos novos. Sem conta padrão, o bot usa a conta citada na mensagem ("uber 23 nubank"), depois a padrão do usuário, depois a última usada pelo bot.

Para perguntas ao assistente e leitura de comprovantes, a IA precisa estar ligada para a pessoa (o mesmo interruptor do chat do app).

## Problemas comuns

- **O bot não responde:** confira `bin/rails telegram:webhook_info`. `last_error_message` com 401 indica segredo diferente entre o Railway e o registrado; registre o webhook de novo. Confira também se o worker está rodando: as mensagens são processadas em jobs.
- **"Este chat ainda não está vinculado":** gere um novo link nas configurações; o código anterior pode ter expirado.
- **O lembrete não chega:** ele usa o fuso horário da família (Configurações → Preferências) e só é enviado se nada foi anotado à mão naquele dia.
