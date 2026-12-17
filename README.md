# hyperos-unlock-timing

Automatiza a **solicitação oficial de permissão de desbloqueio** do bootloader em
celulares Xiaomi/POCO/Redmi com **HyperOS Global**, disparando o pedido no milissegundo
em que a cota diária reabre (00:00 de Pequim), com a mira calibrada pelo **relógio do
próprio servidor** da Xiaomi.

> **English summary:** a cron-driven tool that sends the official Xiaomi Community
> "apply for bootloader unlock" request timed to the millisecond of the daily quota
> reset (00:00 Beijing). It calibrates the send time against the server's own clock
> (HTTP `Date` header flips), fires a prebuilt request over the calibrated keep-alive
> connection, and auto-tunes its aim day by day. It got a POCO X7 Pro (rodin, HyperOS 3,
> Global) approved after 10 daily attempts. It only talks to Xiaomi's official API with
> your own account; it does not bypass anything and does not unlock the phone by itself.

Fork de [hediondom/hyperos-unlock-request](https://github.com/hediondom/hyperos-unlock-request)
(MIT). Testado num **POCO X7 Pro (rodin, MT6899, HyperOS 3 / Android 16, Global)**,
disparando do Brasil (UTC−4, ~190 ms até o servidor em Singapura): **aprovado na 10ª tentativa**.

## O que isto faz e o que não faz

- Faz o **mesmo pedido** do app Mi Community (`/bbs/api/global/apply/bl-auth`), com a sua
  própria conta, só que no instante certo. Uma solicitação por dia.
- **Não** desbloqueia o aparelho, **não** apaga nada, **não** contorna proteção alguma.
  Depois de aprovado, o desbloqueio em si continua sendo pelo caminho oficial
  (Status do Mi Unlock → MiUnlockTool/Mi Flash Unlock → fastboot), com a espera da Xiaomi.
- O cookie fica só na sua máquina (`cookie.txt`, no `.gitignore`) e só vai para
  `sgp-api.buy.mi.com`.

## Por que o timing importa

A cota de aprovações da Xiaomi abre às 00:00 de Pequim e esgota em milissegundos.
O servidor avalia só o **primeiro** pedido de cada conta (os seguintes, no mesmo minuto,
recebem `apply_result=6`, "try again in a minute"). A resposta de cota cheia traz a data
de nova tentativa, o que mostra de que lado do reset o pedido caiu:

- retry = hoje → chegou **antes** do reset (`ARRIVED EARLY`);
- retry = amanhã → chegou **depois**, com a cota já cheia.

## Como funciona

1. **NTP + âncora monotônica:** o relógio de referência não pula se o sistema ajustar a hora.
2. **Calibração pelo relógio do servidor** (de T−170 s a T−8 s): uma escada adaptativa de
   `HEAD /` mira a virada do segundo do header `Date` e mede quando, no relógio da Xiaomi,
   um pedido enviado agora é processado. Isso cancela o erro do NTP e a assimetria da rota.
   Dispersão típica: 2–4 ms.
3. **Disparo 1 numa conexão TLS própria**, a mesma usada na calibração (mesmo nó do
   front-end), com a requisição **pré-montada**: no instante só os bytes são escritos.
4. **A conexão nunca fica ociosa por mais de ~5 s:** o servidor derruba keep-alive ocioso
   entre 15 e 20 s. Na versão original a conexão calibrada era trocada em silêncio antes do disparo.
5. **Disparos extras** (+20, +50, +90, +150 ms) cobrem a perda do primeiro.
6. **Calibrador diário** (`analyze_and_calibrate.sh`): lê a mira real do dia (linha `[Aim]`)
   e qual disparo foi de fato avaliado. Desce 3 ms por dia até ver um `ARRIVED EARLY` (marcado em
   `logs/boundary.txt`) e então ajusta de 1 em 1 ms. Dias com calibração fraca não mexem na mira.
   Ao ser aprovado: grava `STATUS.txt`, notifica (`notify-send`) e **remove o cron**.

## Uso

Requisitos: Linux com `cron`, Python 3.10+, máquina ligada e sem suspender no horário do reset.
Conta Xiaomi com mais de 30 dias, logada no celular; região Global no app Mi Community.

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```

1. **Cookie:** abra <https://c.mi.com/global/> logado com a mesma conta do celular,
   F12 → Application → Cookies → copie o valor de `new_bbs_serviceToken` e cole em
   `cookie.txt`, na raiz do repositório (`chmod 600 cookie.txt`).
2. **Verificar** (não envia pedido):
   ```bash
   bash scripts/check_status.sh
   ```
   Esperado: `Not approved yet; the account can apply (normal).`
3. **Ensaio** completo de timing, em ~3,5 min, só com `HEAD` (não envia pedido):
   ```bash
   bash scripts/rehearsal.sh
   ```
4. **Agendar** (o horário é calculado para o seu fuso: 23:56 de Pequim):
   ```bash
   bash scripts/setup_cron.sh          # instala
   bash scripts/setup_cron.sh remove   # remove
   ```
   Uma checagem do cookie roda 3 h antes e avisa se ele expirou.

Logs em `logs/attempts.log` (cada tentativa) e `logs/calibration.log` (decisões da mira).

## Depois de aprovado

1. No celular, com **dados móveis** e Wi-Fi desligado: Opções do desenvolvedor →
   **Status do Mi Unlock → Adicionar conta e dispositivo**. Se der "Não foi possível verificar.
   Faça login em sua conta…", a sessão da conta Xiaomi no celular expirou (o cartão da conta
   nas Configurações fica em "Verificando…"). Entre de novo na conta (redefina a senha se
   preciso) e tente outra vez.
2. **Não vincule de novo** depois do "Adicionado com sucesso": isso zera a espera.
3. Espere o prazo da Xiaomi (~72 h no HyperOS Global) e desbloqueie com o
   [MiUnlockTool](https://github.com/MiForge/MiUnlockTool) em fastboot.
   **O desbloqueio apaga todos os dados do aparelho.**

## Histórico real (POCO X7 Pro, dez/2026)

| Dia | Mira real do disparo 1 | Resultado |
|---|---|---|
| 08–09/12 | ~+43 / +38 ms (sem calibração pelo servidor) | cota cheia, depois do reset |
| 10/12 | RTT/2 (calibração rejeitada) | cota cheia |
| 11–13/12 | +7 / +5 / +4 ms (margem automática) | cota cheia |
| 14/12 | +1 ms | cota cheia (avaliado o disparo 2, +21 ms) |
| 15/12 | −2 ms | cota cheia, depois do reset |
| 16/12 | −5 ms | cota cheia (avaliado o disparo 2, +15 ms) |
| **17/12** | −8 ms | **APPROVED** (avaliado o disparo 2, +12 ms) |

Observações:
- Mirando até 8 ms **antes** de 00:00 no relógio do front-end, nunca veio `ARRIVED EARLY`.
  Há uma fila de ~4 s no reset (o pedido avaliado responde em 2,6–4,4 s; os outros em
  ~450 ms), então a ordem de chegada ao avaliador pesa mais que o relógio do front-end.
- Em 3 de 4 dias o disparo 1 chegou ao avaliador **depois** do disparo 2, enviado 20 ms
  mais tarde por outra conexão. Hipótese não comprovada: nós diferentes do front-end têm
  caminhos diferentes até o avaliador na hora de pico.

## Aviso

Uso por sua conta e risco, só com a sua própria conta e o seu próprio aparelho.
Desbloquear o bootloader apaga os dados, pode afetar a garantia e desativa o
"Encontrar dispositivo". Este projeto não tem relação com a Xiaomi.

## Licença

MIT. Veja [LICENSE](LICENSE) e [scripts/LICENSE.hyperos-unlock-request](scripts/LICENSE.hyperos-unlock-request).
