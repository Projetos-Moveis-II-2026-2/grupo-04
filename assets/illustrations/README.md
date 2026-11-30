# Ilustrações de Autenticação - Olimpus

Este diretório contém os vetores SVG do Storyset utilizados no fluxo de autenticação do aplicativo Olimpus.

## Fonte e Licença

- **Origem**: [Storyset](https://storyset.com) (Freepik Company, S.L.)
- **Cor principal aplicada**: `#2E7D32` (alinhada à cor semente `AppColors.seed` do Olimpus, substituindo a cor principal original)

### Termos de Uso e Pendência de Licença

Conforme os termos oficiais do Storyset ([storyset.com/terms](https://storyset.com/terms)):
- **Exigência de Atribuição**:
  > *"The authorization to use the Storyset Content shall be free provided that any use of the Storyset Content by the User is credited to the Company/Website as stated by the Company from time to time."*
- **Restrição de Dispositivo e Distribuição**:
  > *"The Company authorises the User in a non-transferable, limited, non-exclusive manner and on a worldwide basis for the duration of the relevant rights; to download, use and modify the Storyset Content, in a device the User owns or controls and only for the purposes and uses allowed in these Terms."*
  > *"The User does not acquire any right as a result of the use of the Storyset Content. In particular, the User is not authorised to distribute, resell or rent any Storyset Content (or any modification of any Storyset Content)."*

**Pendência registrada**: Os termos oficiais do Storyset exigem atribuição com link e **não afirmam permitir explicitamente embutir e redistribuir os vetores em aplicativo distribuído publicamente a terceiros**. A inclusão destes assets foi decidida pelo usuário/coordenador com ciência prévia dessa restrição e pendência de licença, sem que a licença seja declarada como confirmada para distribuição irrestrita. A atribuição é mantida de forma obrigatória e visível na tela de Créditos (`settings_page.dart` -> `CreditsPage`).

## Mapeamento de Arquivos e Fontes Oficiais

| Arquivo Local | Tela de Uso | Descrição | URL no CDN (Freepik Labs) |
| :--- | :--- | :--- | :--- |
| `auth_login.svg` | `login_page.dart` | Pessoa agachando com barra, [Workout (Rafiki)](https://storyset.com/illustration/workout/rafiki) | `https://stories.freepiklabs.com/storage/2077/208-Workout_Artboard-1.svg` |
| `auth_register.svg` | `register_page.dart` | Pessoa correndo, [Jogging (Rafiki)](https://storyset.com/illustration/jogging/rafiki) | `https://stories.freepiklabs.com/storage/1199/15-Jogging_Artboard-1.svg` |
| `auth_forgot_password.svg` | `forgot_password_page.dart` (envio) | Pessoa com cartas e caixa de correio, [Mailbox (Rafiki)](https://storyset.com/illustration/mailbox/rafiki) | `https://stories.freepiklabs.com/storage/1237/Mailbox-01.svg` |
| `auth_confirmation.svg` | `confirmation_pending_page.dart` e `forgot_password_page.dart` (sucesso) | Pessoa no notebook com envelope, [Mail sent (Pana)](https://storyset.com/illustration/mail-sent/pana) | `https://stories.freepiklabs.com/storage/1319/Mail-sent_Mesa-de-trabajo-1.svg` |
| `auth_reset_password.svg` | `reset_password_page.dart` | Pessoa correndo com um cachorro, [Jogging (Pana)](https://storyset.com/illustration/jogging/pana) | `https://stories.freepiklabs.com/storage/1399/Jogging-01.svg` |

Todos os arquivos foram baixados diretamente do CDN oficial (`stories.freepiklabs.com`) sem necessidade de criação de conta, cobrança ou contorno de mecanismos de proteção.
