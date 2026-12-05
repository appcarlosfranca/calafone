# CalaFone — Etapa 1

Código-fonte mobile React Native / Expo, com backend Supabase. Base de desenvolvimento para Android e iOS, incluindo tablets. Não é APK, IPA, PWA ou serviço publicado. O motor de chamadas NÃO está presente; nenhuma chamada é bloqueada nesta etapa. O painel indica isso explicitamente.

## 1. Entregas

- `App.js`: interface de pré-acesso, login por número internacional ou e-mail, cadastro, OTP, recuperação, oferta anual, painel de licença e pré-painel administrativo.
- `assets/logo.png`: conversão PNG da imagem oficial enviada, sem redesenho.
- `src/themes.mjs`: sete paletas selecionáveis antes do login e em todas as telas, persistidas no armazenamento seguro. O tema 3 realça o cartão de status; os outros compartilham uma estrutura responsiva consistente. As referências visuais originais não foram anexadas como sete imagens completas; o layout foi derivado das descrições aprovadas.
- `src/storage.js`: armazenamento seguro de sessão e licença em Keychain/Keystore via SecureStore; ID aleatório de instalação e segredo de 256 bits. A instalação não é um IMEI e não comprova o SIM físico. A reinstalação pode criar outra identidade; iOS pode preservar o Keychain.
- `src/license.mjs`: máquina de estados local; `src/api.js`: assinatura Ed25519 verificada offline e integração; `src/reminders.js`: notificações locais discretas, mediante permissão.
- `backend/schema.sql`: schema inicial e transações de ativação, limite de instalações, substituição e compra, com RLS habilitada e sem escrita do cliente. Não foi aplicado a um banco real.
- `supabase/functions/entitlement/index.ts`: Edge Function que verifica a identidade no Auth, confirma OTP de ativação, emite autorização assinada, oferece consulta de preços e operações administrativas. A chave privada e a role de serviço nunca entram no app.
- `tests/`: testes unitários independentes de dependências externas, incluindo contraste de texto.

## 2. Decisões provisórias explícitas

| Item | Padrão inicial | Onde alterar |
|---|---|---|
| Trial | 7 dias | cf_settings.trial_days |
| Carência | 7 dias, inclusive para o trial | cf_settings.grace_days |
| Acesso anual | 1 ano civil desde a confirmação, ou extensão do vencimento anual vigente | cf_confirm_payment |
| Instalações | 2 por licença, sem diferenciar telefone de tablet | cf_settings.device_limit; licença individual em cf_licenses.device_limit |
| Intervalo entre substituições | 24 horas, salvo aprovação administrativa | cf_settings.replacement_hours |
| Lembretes | 1 por dia nos 7 dias anteriores ao vencimento, no horário correspondente ao vencimento | src/license.mjs |
| Preço | indefinido, em centavos BRL; compra indisponível até configuração | cf_settings.annual_price_cents |
| Pagamento | pedido e conciliação manual pelo administrador; não há gateway, cobrança real, Pix gerado ou webhook | integração futura |
| Autenticação | número +55 e DDD, ou e-mail confirmado e senha; OTP de 6 dígitos na ativação | Supabase Auth |

O cadastro inicial valida o telefone, e a primeira ativação solicita um segundo SMS para comprovar o vínculo da instalação; isso acrescenta uma etapa e custo de SMS, sem exigir SMS durante a utilização offline. A revalidação de número usa o fluxo phone_change do Auth, seguido do OTP de ativação. O aplicativo não lê automaticamente o número da linha nem o ICCID; um SIM trocado mantendo o mesmo número não é detectável por esta implementação. A licença está associada à conta, instalação e número validado, não a uma prova de propriedade física de um chip.

O trial é único por conta enquanto o registro existir. Exclusão/recriação de contas e instalação clonada em aparelhos comprometidos requerem controles antifraude adicionais. Uma instalação é vinculada a uma única conta no backend; mudança de titularidade exige suporte. A assinatura evita edição casual da licença, mas não impede adulteração do SO ou do app em aparelho com root/jailbreak. A revogação de outra instalação só é conhecida por ela após nova consulta online; a autorização previamente assinada pode continuar offline até sua data limite. O intervalo de segurança impede trocas consecutivas sem autorização administrativa.

O estado de licença é independente do futuro serviço de triagem. A ausência de rede não deve ser confundida com expiração. Após a carência, a UI sinaliza acesso vencido; o comportamento do futuro motor nessa condição e a política de segurança de chamadas de emergência precisam ser validados antes da Etapa 2. Nenhum bloqueio será interrompido por este código, porque ainda não existe motor. O relógio local é monitorado para detectar retrocesso superior a cinco minutos; não constitui relógio confiável contra um atacante com controle do dispositivo.

## 3. Configurar Supabase (projeto dedicado)

1. Crie ou selecione um projeto exclusivo CalaFone. No SQL Editor, execute `backend/schema.sql` em um banco novo. O script é transacional, mas não idempotente; não aplique sobre tabelas existentes sem revisão. Se usar CLI, gere uma migração com `supabase migration new calafone_stage1` e copie o SQL para ela. Não aplique as duas vezes.
2. Em Authentication, habilite Phone e Email, confirme que a confirmação por telefone está habilitada e configure um provedor SMS suportado, como Twilio. Use OTP de 6 dígitos; configure limites de envio, rate limiting, CAPTCHA conforme o fluxo de produção e SMTP real. Sem provedor não haverá SMS. Configure senha mínima de 8 caracteres também no servidor.
3. Nas mensagens de alteração de e-mail e recuperação de senha, inclua `{{ .Token }}` (código), em vez de depender unicamente de links. Para adição inicial de e-mail, confirme o fluxo em homologação. Alteração posterior de e-mail já confirmado não está implementada na UI; se necessário, use um fluxo de suporte seguro. Conta sem e-mail confirmado não terá recuperação por e-mail; o cadastro oferece adicionar um e-mail, inclusive após ativar.
4. Execute localmente `node backend/keys.mjs` e guarde a chave privada em um gerenciador de segredos. Não envie o resultado a terceiros. Configure o secret `CALAFONE_LICENSE_PRIVATE_KEY_HEX` no painel de Edge Functions. O backend usa `SUPABASE_URL`, `SUPABASE_ANON_KEY` e `SUPABASE_SERVICE_ROLE_KEY` disponíveis na função; confirme que essas variáveis estão configuradas. Não use chave de serviço no mobile.
5. Instale/autentique a CLI Supabase e, na raiz deste pacote, inicialize a configuração se inexistente (`supabase init`), vincule somente o projeto CalaFone (`supabase link --project-ref SEU_REF`) e publique a função `supabase functions deploy entitlement --no-verify-jwt`. A opção é necessária para permitir a consulta pública de preços; a própria função autentica todas as demais ações com `auth.getUser(token)` e verifica `app_metadata` de administrador. Não publique outras funções sem verificação de identidade. Confirme opções com `supabase functions deploy --help`. Não rode comandos contra produção sem conferir a referência.
6. Defina o preço no SQL Editor. Exemplo de sintaxe, sem determinar o valor comercial: `update public.cf_settings set annual_price_cents = <VALOR_EM_CENTAVOS> where singleton;` Substitua o marcador por um inteiro positivo. Valores atuais de trial e limite são copiados para novas licenças; mudanças não alteram automaticamente licenças anteriores.
7. Para conceder acesso administrativo, use um usuário real já criado no Auth. Pelo SQL Editor do administrador, substitua o UUID: `update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"calafone_admin":true}'::jsonb where id = 'UUID-DO-ADMIN';` Nunca use user_metadata. Faça novo login. A autorização do painel é verificada pelo backend a cada operação, não apenas por botão na interface. Antes de comercializar, exija MFA de administrador e implemente monitoramento de abuso.
8. Rode os advisors do Supabase e o roteiro `backend/VALIDACAO.md`. Verifique que anon/authenticated não possuem acesso às tabelas ou RPCs privadas.

## 4. Rodar o app

Pré-requisitos: Node >=20.19, npm, Android Studio/SDK para build Android local, Xcode/macOS para iOS local (ou serviço de build EAS com credenciais apropriadas).

```sh
cp .env.example .env
# Preencha URL, publishable key e chave pública Ed25519 (64 caracteres hex).
npm install
npx expo install --check
npm test
npx expo start
# Para builds nativos de desenvolvimento:
npx expo run:android
# Em macOS:
npx expo run:ios
```

No Windows, use `Copy-Item .env.example .env` no PowerShell. Com o backend não configurado, o app mostra as telas e temas e informa que operações online não estão disponíveis. Não há credenciais de demonstração nem licença fictícia. Para distribuir ao público, será necessário configurar assinatura, builds de distribuição, políticas de loja, testes em dispositivos reais e requisitos de privacidade.

Dependências foram declaradas com versões exatas. O acesso ao registro npm falhou (EAI_AGAIN); não foi possível gerar lockfile, confirmar disponibilidade de todas as versões ou instalar bibliotecas. Antes de rodar, verifique compatibilidade com `npx expo install --check`, gere e versione `package-lock.json`. Não considere a configuração pronta para distribuição até que o build e os testes de integração sejam concluídos.

## 5. Arquitetura e continuidade

```
UI mobile ── Supabase Auth (online: senha/OTP)
      └───── Edge entitlement ── Postgres (RLS + RPCs service_role)
                  └── autorização Ed25519 assinada
                             └── armazenamento seguro local ── estado de licença + lembretes
                                                             └── futuro motor nativo (Etapa 2)
```

O estado local é calculado a partir da licença assinada, sem depender de token Auth válido ou internet. A UI pode abrir a licença em cache antes de recuperar a sessão online. Atualização de licença é manual nesta versão; sincronização automática, configurações e log telefônico são parte da Etapa 3. Alertas administrativos são registros persistidos e consultáveis no painel, não notificações push. A auditoria existente registra ativação, substituição, renovação e consulta da licença; não comprova que chamadas foram triadas. A futura auditoria de permissões, modos e decisões de triagem será adicionada nas etapas correspondentes.

Na Etapa 2, a camada nativa deverá ler uma autorização local verificada sem depender da execução do JS ou do Auth online; portar a verificação para Kotlin/Swift e projetar o armazenamento compartilhado seguro. Android CallScreeningService é uma API nativa, sujeita ao papel de triagem, permissões e regras do SO. iOS Call Directory bloqueia números específicos e não oferece a mesma lógica de allowlist dinâmica; opções nativas de silenciamento devem ser apresentadas sem prometer equivalência. WhatsApp não é interceptado diretamente. O app não promete compatibilidade universal nem captura de chamadas sem sinal celular.

Referências técnicas consultadas:
- https://supabase.com/docs/guides/auth/phone-login
- https://supabase.com/docs/guides/auth/quickstarts/react-native
- https://supabase.com/docs/guides/functions/auth-headers
- https://supabase.com/changelog.md
- https://developer.android.com/reference/android/telecom/CallScreeningService
- https://developer.apple.com/documentation/callkit/identifying-and-blocking-calls

## 6. Estado da validação

Executados: 10 testes unitários de licença, datas, carência, lembretes e contraste textual (todos aprovados); análise sintática do JS/JSX/TS (0 erros). Não executados: instalação npm, compilação Android/iOS, testes de interface em aparelhos, PostgreSQL/Supabase remoto, SMS real, confirmação por e-mail, Ed25519 de ponta a ponta com as dependências declaradas, notificação real, compra e concorrência no banco. Não houve publicação ou alteração de projetos externos. Não é uma versão certificada para produção.
