# Homologação física — CalaFone, Etapa 2

Estado de todos os ensaios abaixo: **PENDENTE em aparelho real**. Os testes unitários Java e JS não são prova de funcionamento telefônico. Não use para chamadas críticas até validar. Use números de teste consentidos; nunca ligue para serviços reais de emergência apenas para testar. Use ambiente controlado/simulador para a regra 190/192/193.

| ID | Procedimento | Aceite |
|---|---|---|
| H01 | Prebuild Expo SDK 54 e Gradle; conferir registro do pacote e manifest; instalar no Android 10+ | APK instalado; bridge disponível, serviço registrado |
| H02 | Configurar Supabase e OTP, ativar licença, fechar app, desligar dados e Wi-Fi | Licença local válida; status não depende da rede |
| H03 | Conceder papel de triagem, contatos e ligar proteção | Estado pronto; sem permissões de Call Log ou acessibilidade |
| H04 | Chamar de número desconhecido com tela bloqueada e desbloqueada | Sem toque/vibração/interface de chamada; registro local correto; histórico do SO permitido |
| H05 | Chamar de contato salvo sem DDD, com DDI, com formatação diferente | Chamada entregue segundo volume e DND |
| H06 | Adicionar, editar, remover contato com app aberto e depois com processo encerrado normalmente | Cache atualizado; decisão acompanha a agenda |
| H07 | Estrelar/desestrelar favorito; configurar DND para favoritos | Prioridade de passagem; som depende do sistema |
| H08 | Simular números 190,192,193, sem discar serviços de emergência reais | Política permite as três chamadas |
| H09 | Discar número de teste não salvo; receber retorno antes/depois de 15/30 min | Libera só na janela e se o serviço observou a saída |
| H10 | Insistência N=2 e N=3, janelas de 2 e 3 min, depois N=4/X=10 | Primeiras tentativas bloqueadas; tentativa que atinge limite liberada; expiração correta |
| H11 | Desabilitar insistência | Desconhecidos continuam bloqueados mesmo repetindo |
| H12 | Abrir por 15 min, fechar app e chamar antes/depois; testar cancelamento imediato | Liberação durante abertura e bloqueio no vencimento |
| H13 | Alterar relógio e reiniciar durante abertura | Encerramento seguro; licença não aceita retrocesso relevante |
| H14 | Testar ambas as linhas de aparelho dual SIM, mesmo número em SIMs diferentes | Registrar se SO fornece conta; verificar escopo e informar compartilhamento quando ausente |
| H15 | Número oculto ou indisponível, com consentimento | Documentar comportamento real do SO, sem prometer captura |
| H16 | Revogar contatos, papel, bloquear Keystore ou forçar falha de cache | Status não declara ativo; serviço não bloqueia cegamente; recuperação após restaurar requisitos |
| H17 | Aplicativo em segundo plano, Doze, encerramento normal, reinício e primeiro desbloqueio, configurações OEM | Confirmar entrega real dos callbacks; registrar limitações por modelo; testar encerramento forçado separadamente |
| H18 | Teste em carência, depois expiração; reativação com SMS; logout e troca de usuário | Proteção independente de rede dentro da validade; passagem normal após expirar ou deslogar |
| H19 | Testar iPhone com Silenciar Desconhecidos e Foco; testar WhatsApp com ajuste nativo | Nenhuma indicação falsa de que CalaFone controla essas chamadas |
| H20 | 5 mil ou mais contatos, processo frio/quente, chamadas consecutivas e concorrentes | Medir latências, fallback de 3 s e prazo de 5 s; confirmar ordem de registros |
| H21 | 24h de uso controlado antes/depois com mesma carga | Medir bateria, alertas, chamadas perdidas e falsos positivos; não inferir economia só de teste lógico |
| H22 | Verificar backup, inspeção de arquivos e tráfego do app durante triagem | Sem conteúdo sensível em claro no armazenamento persistente da triagem; nenhum tráfego do motor |
| H23 | Verificar 7 temas, orientação, fontes grandes, celular pequeno/tablet, login/admin | Sem regressão visual e funcional; sem sobreposição |
| H24 | Dispositivo sem telefonia / papel indisponível; Android anterior a 10 | UI informa indisponibilidade; não anuncia proteção |

Critério para avançar à produção: build reproducível assinado, validação ponta a ponta com pelo menos dois fabricantes Android e versões diferentes, documentação de limites de plataforma, revisão de segurança/privacidade, teste de revogação/licença e aceite explícito dos desvios. A Etapa 3 não deve substituir o serviço nativo por timers JavaScript ou por requisições de rede no caminho de triagem.
