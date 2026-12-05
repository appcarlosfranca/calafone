# CalaFone 1.1.0 — Etapas 1 + 2

Pacote cumulativo de código-fonte. A Etapa 1 (identidade oficial, sete temas, acesso, licenças e backend) é preservada; a Etapa 2 adiciona serviço nativo de triagem Android e painel local. **Não é APK/IPA, não foi publicado e não foi homologado em telefone real.** Não confundir o estado de pré-requisitos da UI com confirmação de bloqueio efetivo.

## 1. Instalação e compilação

- Android: Android 10 (API 29) ou posterior para o papel de triagem; a UI pode funcionar em versões suportadas pelo Expo SDK 54, sem triagem abaixo de 29. O dispositivo deve ter telefonia e oferecer o papel `ROLE_CALL_SCREENING`.
- iOS: interface e orientação para usar o silenciamento nativo. Sem motor dinâmico interceptador de chamadas celulares. Tablets sem telefonia servem para acesso e consulta, não triagem.
- Este projeto exige compilação nativa. Expo Go, GitHub Pages e PWA não carregam `CallScreeningService`. Não há novo backend a aplicar: schema e Edge Function da Etapa 1 permanecem iguais.
- Pré-requisitos: Node.js compatível com Expo SDK 54, JDK 17, Android SDK e Android Studio configurados; Xcode em macOS para iOS. Use versões compatíveis do SDK/Gradle geradas pelo Expo. Consulte `README_ETAPA1.md` para criar/configurar o projeto Supabase, SMS, preços, chave Ed25519 e `.env` antes de ativar a proteção. Não exponha a service role ou a chave privada no aplicativo.

```sh
npm install
npm test
bash tests/run-native-tests.sh
npx expo prebuild --platform android
npx expo run:android --device
```

O plugin `plugins/withScreening.js` copia os seis arquivos Java para o projeto Android, declara o serviço com `BIND_SCREENING_SERVICE`, adiciona `READ_CONTACTS` e registra o pacote React Native no template Kotlin gerado pelo Expo. Se a estrutura do template mudar, o plugin falha explicitamente, sem omitir o serviço. Inspecione `android/app/src/main/AndroidManifest.xml` e `MainApplication.kt` depois do prebuild. Preserve o `package-lock.json` gerado durante a instalação. Para compilar um APK de distribuição, depois de homologar, configure a assinatura release e execute a tarefa Gradle apropriada ao ambiente; nenhum APK está incluído.

No Android, após login e licença válida (teste, anual ou carência): selecione o CalaFone no papel de triagem, conceda contatos, verifique otimização de bateria, ative a proteção. Use o próprio celular para chamar e outro para testar. Desligue Wi-Fi e dados móveis, mas mantenha sinal de telefonia. A falta de sinal celular não pode ser resolvida pelo app.

## 2. Motor e precedência

A política Java `Rules.java` roda sem JS, internet ou Supabase. O `ScreeningService` é vinculado pelo Android Telecom antes de tocar e responde com `setDisallowCall(true)`, `setRejectCall(true)` e `setSkipNotification(true)` para o caso `BLOCK`; não solicita ocultar o histórico de chamadas do sistema. As demais decisões permitem que o Android siga suas regras normais. A ordem é:

1. Números exatos 190, 192 e 193 (quando entregues à API) sempre passam.
2. Proteção desligada ou licença inválida: passagem normal.
3. Identificação insuficiente ou agenda indisponível: passagem normal de segurança (fail-open).
4. VIPs (favoritos do provedor de contatos) e contatos: correspondência pelos últimos 8 dígitos. Números curtos identificados são comparados integralmente.
5. Retorno recente (15–30 min, padrão 30): identidade completa normalizada e escopo da linha, quando disponível; chamadas de saída observadas pelo serviço, não confirmação de atendimento.
6. Abertura temporária (padrão 15 min; 1–120 min): libera desconhecidos enquanto ativa; encerra por tempo de parede e relógio monotônico, ou no reinício detectado do aparelho.
7. Insistência (padrão 2 chamadas em 3 minutos; editável 2–20 chamadas/1–120 min; pode desligar): a tentativa que alcança o limite é liberada; conta tentativas anteriores elegíveis na janela, por identidade completa normalizada.
8. Demais desconhecidos identificados: rejeição silenciosa solicitada ao Android.

O padrão de normalização da agenda segue a decisão aprovada dos últimos oito dígitos. Ele pode liberar um número de outro DDD que coincida nesses oito dígitos, inclusive spoofing. Não é mecanismo de autenticação da origem; não foi substituído por comparação de número integral. Para retorno/insistência, o DDD é preservado para reduzir colisões; números entregues sem DDD podem não ser reconhecidos como equivalentes nesses dois recursos. Números de retorno de serviços de emergência podem ser diferentes de 190/192/193 e não são garantidamente reconhecidos pela API. Recomenda-se usar abertura temporária ou desativar filtro se aguardar uma ligação crítica.

## 3. Cache e persistência

- `Vault.java`: AES-256-GCM com IV aleatório por gravação, chave gerada/guardada no Android Keystore, arquivos atômicos dentro de `noBackupFilesDir`, sem dados em texto plano persistente. AAD separa arquivo de contatos e estado. A memória contém o índice de chaves e dados transitórios; não protege contra dispositivo comprometido/root.
- `ScreeningStore.java`: lê o provedor de contatos e monta dois conjuntos de chaves; observa alterações no provedor e revalida em até 60 s quando consultado, além de reconsultar na inicialização fria. Lê o snapshot criptografado para detectar igualdade e evitar regravação; não autoriza decisões usando uma agenda possivelmente desatualizada após morte do processo. Cache em memória para decisões quentes; tamanho da agenda, inicialização e I/O podem afetar latência. O serviço usa fallback de 3 s e permite a chamada se não obtiver uma decisão válida; o Android impõe prazo de 5 s. Não há promessa de resposta em milissegundos sem medir no aparelho.
- Estado nativo guarda configuração, autorização local, tentativas recentes, saídas recentes e eventos observados. Registros limitados a 500 e retenção de 30 dias durante novas gravações; limpeza manual disponível. Histórico preliminar individual; agrupamento, resumos e exportação são da Etapa 3. Nenhum número ou contato é enviado ao Supabase nesta etapa.
- Licença: o JS verifica a assinatura Ed25519 e o vínculo da instalação com o mecanismo da Etapa 1; o bridge transmite metadados já verificados ao serviço, que os sela no vault nativo e aplica validade/carência/retrocesso do relógio offline sem iniciar o JS. Não é uma segunda verificação Ed25519 no Java, e não resiste a adulteração do próprio código. Troca de conta, revogação detectada online e logout limpam a autorização nativa. Depois da carência o filtro deixa as ligações passarem, sem exigir rede para decidir. Revogações remotas não são instantâneas offline.

## 4. Limites reais de plataforma (não são recursos simulados)

- Android: a documentação informa que `CallScreeningService` não recebe chamadas ocultas, restritas, indisponíveis ou de telefone público em certas apresentações. Não há como prometer interceptação universal. `getAccountHandle` não consta na lista de campos garantidos de `Call.Details`; se vier preenchido, o app usa hash da conta telefônica como escopo de retorno/insistência; caso contrário, usa um escopo por aparelho (exceções podem atravessar chips). Aparelhos distintos têm estado independente. Não há seleção de política individual por SIM nesta etapa.
- O serviço é iniciado pelo próprio Telecom, sem polling de telefonia, sem foreground service permanente e sem rede no caminho crítico. Há atalho aos ajustes de otimização de bateria. Encerramento forçado, aparelho bloqueado antes do primeiro desbloqueio, restrições de fabricante, perda do papel/permissões e falhas de armazenamento podem impedir o serviço. A economia de bateria é uma expectativa, não medida. O Android pode manter eventos no histórico e interfaces específicas da operadora/fabricante.
- Os favoritos são liberados pela triagem. O app não força toque contra o modo silencioso, volume zero ou Não Perturbe; configure as exceções do próprio sistema. Os modos avançados serão implementados na Etapa 3.
- iOS: Call Directory bloqueia números previamente listados, não oferece o mesmo motor de lista de permissões dinâmica em cada chamada. Nesta versão não foi criada extensão Call Directory, pois não satisfaria o bloqueio de todos os desconhecidos; a tela orienta Ajustes → Apps → Telefone → Filtrar Números Desconhecidos → Silenciar (ou Silenciar Desconhecidos em versões anteriores), além de Foco/Favoritos. Chamadas silenciadas podem ir ao correio de voz e aparecer em Recentes. Não existe paridade de insistência, abertura automática, cache e logs com Android nesta etapa.
- WhatsApp: use Configurações → Privacidade → Chamadas → Silenciar números desconhecidos. A triagem telefônica não intercepta VoIP interno; não há automação da configuração do WhatsApp. Atalho de Não Perturbe no Android e orientação no iOS.

## 5. Organização

- `App.js`, `src/ScreeningPanel.js`: painel integrado ao home autenticado, com status, micro-explicações, permissões, exceções e histórico.
- `src/screening.js`: interface JS para o módulo nativo.
- `native/android/`: Rules, Vault, ScreeningStore, ScreeningService, ScreeningModule, ScreeningPackage.
- `plugins/withScreening.js`: integração automática no prebuild.
- `tests/RulesTest.java`: testes JVM da política pura; `tests/run-native-tests.sh`: execução sem SDK Android.
- `HOMOLOGACAO_ETAPA2.md`: testes físicos obrigatórios.
- `README_ETAPA1.md`, `TESTES_ETAPA1.txt`: registros originais (descrições históricas, não refletem o estado da Etapa 2).
- `backend/`, `supabase/`: preservados da Etapa 1; não configurados em projeto real nesta entrega.

## 6. Referências oficiais

- https://developer.android.com/reference/android/telecom/CallScreeningService
- https://developer.android.com/reference/android/telecom/CallScreeningService.CallResponse.Builder
- https://developer.android.com/training/monitoring-device-state/doze-standby
- https://developer.apple.com/documentation/callkit/identifying-and-blocking-calls
- https://support.apple.com/pt-br/111106
- https://docs.expo.dev/workflow/customizing/
