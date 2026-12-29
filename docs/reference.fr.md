# Référence

[← README](../README.md) · [English](reference.md) · **Français**

Tous les types publics des deux bibliothèques, `VerifNer` et `VerifNerNFC`.
Comment les assembler : le [guide d'intégration](integration.fr.md).

- [Le parcours](#le-parcours) : [`VerifNerFlow`](#verifnerflow),
  [`VerifNerViewController`](#verifnerviewcontroller),
  [`VerifNerFlowOptions`](#verifnerflowoptions),
  [`VerifNerFlowError`](#verifnerflowerror), [`FlowStep`](#flowstep),
  [`VerificationResult`](#verificationresult), [`Verdict`](#verdict)
- [Erreurs affichées dans l'application](#erreurs-affichées-dans-lapplication)
- [Apparence et langue](#apparence-et-langue) : [`Appearance`](#appearance),
  [`AppearanceColors`](#appearancecolors), [`RGBA`](#rgba),
  [`ThemeChoice`](#themechoice), [`Lang`](#lang), [`Branding`](#branding)
- [Documents et selfie](#documents-et-selfie) :
  [`DocumentType`](#documenttype), [`Side`](#side),
  [`FaceModel`](#facemodel), [`Direction`](#direction),
  [`LivenessBurst`](#livenessburst)
- [Utilisation sans interface](#utilisation-sans-interface) :
  [`VerifNerClient`](#verifnerclient), [`ClientSession`](#clientsession),
  [`SessionMode`](#sessionmode), [`SessionStatus`](#sessionstatus),
  [`UploadFiles`](#uploadfiles), [`UploadOptions`](#uploadoptions),
  [`VerifyOutcome`](#verifyoutcome), [`APIError`](#apierror),
  [`VerifNerError`](#verifnererror), [`RetryReason`](#retryreason),
  [`PrecheckAnswer`](#precheckanswer), [`ImageFile`](#imagefile)
- [Puce NFC](#puce-nfc) : [`NfcPolicy`](#nfcpolicy), [`NfcState`](#nfcstate),
  [`ChipReading`](#chipreading), [`NFCChipReader`](#nfcchipreader),
  [`ChipReadProgress`](#chipreadprogress), [`ChipReadStep`](#chipreadstep),
  [`ChipReadError`](#chipreaderror), [`ChipData`](#chipdata),
  [`AccessProtocol`](#accessprotocol), [`MrzKey`](#mrzkey),
  [`MrzKeyError`](#mrzkeyerror)
- [`VerifNerSDK`](#verifnersdk)

## Le parcours

### `VerifNerFlow`

Une `View` SwiftUI : la capture guidée, à afficher en plein écran.

```swift
public init(
    sessionId: String,
    clientToken: String,
    apiUrl: URL = URL(string: "https://api.verifner.com")!,
    options: VerifNerFlowOptions = VerifNerFlowOptions(),
    onComplete: (@MainActor (VerificationResult?) -> Void)? = nil,
    onError: (@MainActor (VerifNerFlowError) -> Void)? = nil,
    onStep: (@MainActor (FlowStep) -> Void)? = nil,
    onExit: (@MainActor () -> Void)? = nil
)
```

| Paramètre | Description |
|---|---|
| `sessionId` | L'`id` de la session (`ses_…`) que votre serveur a reçu de `POST /v1/sessions` |
| `clientToken` | Le `client_token` de la session (`vn_ct_…`), jamais votre clé secrète |
| `apiUrl` | L'origine de l'API. Une version release n'accepte que `https://` : tout le reste échoue avec `insecure_api_url` avant le moindre envoi. `http://` marche en debug, pour une API locale |
| `options` | Tout le reste : [`VerifNerFlowOptions`](#verifnerflowoptions) |
| `onComplete` | Les photos sont reçues, au moment où le dernier écran s'affiche ; une fois par parcours. Résultat `nil` : les photos sont passées mais la réponse s'est perdue sur le réseau. Pour l'affichage seulement |
| `onError` | Un écran d'erreur a été affiché : [`VerifNerFlowError`](#verifnerflowerror) |
| `onStep` | Chaque changement de [`FlowStep`](#flowstep), à commencer par le premier |
| `onExit` | La personne s'en va. S'il est donné, il ajoute un bouton fermer sur le premier écran (à la place du retour des écrans suivants) et « Fermer » sur le dernier écran et sur les écrans d'erreur, et un glissement depuis le bord gauche sur le premier écran l'appelle |

Le parcours lit la session une fois : pour une autre session, affichez un
nouveau parcours (un nouvel élément de `fullScreenCover`, ou
`.id(sessionId)`). Le retirer de l'écran le termine : un envoi en cours
s'arrête et ses photos sont supprimées. Avec SwiftUI, une nouvelle
`options.lang` change la langue d'un parcours déjà affiché. Le sens exact
des callbacks est dans le [guide d'intégration](integration.fr.md#callbacks).

### `VerifNerViewController`

`VerifNerFlow` dans un `UIViewController`, pour les applications UIKit.
Mêmes paramètres d'`init`. Il fixe `modalPresentationStyle = .fullScreen`
et `isModalInPresentation = true` : présentez-le, et fermez-le depuis
`onExit` (et depuis `onComplete` si la personne n'a pas à voir le dernier
écran). Pas disponible depuis un storyboard (`init(coder:)` est
indisponible).

### `VerifNerFlowOptions`

Une structure ; chaque champ est une `var` avec une valeur par défaut, tous
passés par
`init(lang:documentType:selfie:theme:appearance:showVerdict:autoCapture:precheck:liveness:faceModel:country:countries:flagsUrl:nfc:chipReader:gallery:)`.

| Champ | Type | Défaut | Description |
|---|---|---|---|
| `lang` | [`Lang`](#lang) | `.fr` | La langue affichée d'abord. La personne peut changer sur l'écran d'accueil |
| `documentType` | [`DocumentType`](#documenttype)`?` | `nil` | `.passport` saute la page du document ; `.cni` ne propose que des cartes d'identité, dans les pays où VerifNer en lit une ; `nil`, la personne choisit. `.cniOld` ne fait que présélectionner la carte papier là où elle existe |
| `selfie` | `Bool` | `true` | Demander un selfie, comparé au portrait du document |
| `theme` | [`ThemeChoice`](#themechoice) | `.auto` | `.auto` suit le téléphone. Un thème réglé dans la personnalisation de la console l'emporte |
| `appearance` | [`Appearance`](#appearance)`?` | `nil` | Vos couleurs et vos polices, sur toutes les offres |
| `showVerdict` | `Bool` | `false` | Afficher le verdict à la fin, sans ses raisons. Par défaut : « Vérification envoyée » |
| `autoCapture` | `Bool` | `false` | Les photos du document se prennent seules une fois nettes et stables. Par défaut : un déclencheur qui s'allume quand la vue est bonne, et qui marche de toute façon au bout de 8 s |
| `precheck` | `Bool` | `true` | Contrôler chaque photo du document avec le modèle de vision de VerifNer et dire quoi corriger avant de confirmer. Un conseil seulement. Il reçoit une copie de 1024 px au plus, en JPEG de qualité 0,6 ; après un contrôle resté sans réponse 7 s, les suivants sont sautés |
| `liveness` | `Bool` | `true` | Après le selfie, le mouvement de tête (gauche et droite, dans un ordre au hasard, 2,2 s chacun), avec jusqu'à 12 images de 320 px envoyées avec le selfie. Demande `selfie` |
| `faceModel` | [`FaceModel`](#facemodel) | `.builtin` | Le détecteur de visage du selfie |
| `country` | `String?` | `nil` | Le pays émetteur choisi au départ, en alpha-3 (`"SEN"`) ou alpha-2. Par défaut le Niger s'il est proposé, sinon le premier de `countries` |
| `countries` | `[String]?` | `nil` | Les pays proposés, en alpha-3 ou alpha-2 ; les codes inconnus sont ignorés. `nil` : tous les pays. Le passeport est proposé pour chacun, la carte d'identité seulement là où VerifNer en lit une. Un seul pays : pas de choix |
| `flagsUrl` | `URL?` | `https://cdn.verifner.com/flags` | Adresse de base des drapeaux ronds (`<url>/sn.svg`), ou `nil` pour le code du pays dans un disque |
| `nfc` | [`NfcPolicy`](#nfcpolicy) | `.off` | Lire la puce du document après ses photos |
| `chipReader` | `(any `[`ChipReading`](#chipreading)`)?` | `nil` | Le lecteur de puce, `NFCChipReader()`. Sans lecteur, le téléphone compte comme n'en ayant pas : une étape de puce facultative est sautée, une étape obligatoire dit que la vérification ne peut pas continuer |
| `gallery` | `Bool` | `false` | Proposer une photo de la photothèque pour le document (jamais le selfie), par `PHPickerViewController` : aucune autorisation demandée. Le parcours travaille sur une copie et la supprime |

### `VerifNerFlowError`

`struct VerifNerFlowError: Error, Sendable, Equatable`, passée à `onError`.

| Membre | Description |
|---|---|
| `code: String` | Pourquoi : voyez [erreurs affichées dans l'application](#erreurs-affichées-dans-lapplication) |
| `message: String` | Ce que la personne a lu, dans la langue du parcours |
| `init(code:message:)` | Pour vos tests |

Sa `description` ne montre que le code.

### `FlowStep`

`enum FlowStep: String`, signalé par `onStep` ; les valeurs brutes sont les
mêmes que dans les autres SDK VerifNer.

| Cas | La personne est sur |
|---|---|
| `intro` | L'écran d'accueil |
| `document` | Le choix du document, ou le choix du pays |
| `prepare` | Les conseils avant les photos du document, « retournez la carte », ou les conseils avant le selfie |
| `front` | La caméra, recto du document (la page de données d'un passeport) |
| `back` | La caméra, verso d'une carte |
| `chip` | L'étape de la puce |
| `selfie` | La caméra du selfie, mouvement de tête compris |
| `review` | Le contrôle d'une photo (ou la préparation d'une photo choisie dans la photothèque) |
| `uploading` | L'envoi |
| `result` | Le dernier écran |
| `error` | Un écran d'erreur |

### `VerificationResult`

Ce que portent `onComplete` et `VerifyOutcome.sent`. Pour l'affichage
seulement : votre serveur décide à partir du webhook ou de
`GET /v1/sessions/:id`.

| Membre | Type | Description |
|---|---|---|
| `id` | `String` | L'identifiant de la vérification (`vrf_…`), pour la retrouver depuis votre serveur |
| `verdict` | [`Verdict`](#verdict) | Pour l'affichage seulement |
| `score` | `Double` | Le score pondéré des contrôles, de 0 à 1 |
| `documentType` | `String` | `passport`, `cni` ou `unknown` |
| `latency` | `TimeInterval` | Le temps pris par l'API, en secondes |
| `createdAt` | `Date?` | Quand la vérification a été enregistrée |

### `Verdict`

`enum Verdict: String` : `verified` (tous les contrôles sont passés),
`review` (une personne de votre organisation doit regarder), `rejected` (le
document ou le visage n'a pas tenu), `unknown` (un verdict que cette version
du SDK ne connaît pas).

## Erreurs affichées dans l'application

Le `code` de [`VerifNerFlowError`](#verifnerflowerror), avec ce que voit la
personne (en français par défaut, en anglais avec `lang: .en`). Chaque écran
d'erreur a aussi « Fermer » quand `onExit` est donné.

| `code` | Cause | Ce que voit la personne |
|---|---|---|
| `unreadable`, `not_an_image`, `extraction_failed` | L'API n'a pas pu lire les photos (422) | « Document illisible ». « Réessayer » ramène aux conseils du document pour de nouvelles photos. La session reste utilisable |
| `session_expired`, `session_completed`, `session_invalid`, tout autre `session_…` | La session a dépassé ses 15 minutes, a déjà servi, ou est introuvable avec ce jeton | « Session expirée », sans nouvel essai : ouvrez une nouvelle session |
| `unauthorized` | Le jeton client ne correspond pas à la session | « Session expirée », sans nouvel essai |
| `insecure_api_url` | Une version release a reçu une `apiUrl` qui n'est pas en `https://` ; rien n'a été envoyé | « Session expirée », sans nouvel essai. Utilisez l'adresse en `https://` |
| `service_busy` | VerifNer est très sollicité (503) ; le SDK a déjà attendu environ 30 s | « Service momentanément indisponible ». « Réessayer » renvoie les mêmes photos |
| `insufficient_balance`, `business_verification_required` | Mode réel : le portefeuille prépayé est vide (402), ou la vérification de l'organisation elle-même n'est pas terminée | « Service momentanément indisponible ». « Réessayer » renvoie les mêmes photos |
| `network` | Pas de connexion après trois essais | « Pas de connexion ». « Réessayer » renvoie les mêmes photos, ou contrôle de nouveau la session quand c'est elle qui a échoué |
| `camera_denied` | L'autorisation caméra a été refusée | « Caméra inaccessible », « Réessayer » et « Ouvrir les réglages » |
| `camera_unavailable` | Pas de caméra (le simulateur), ou elle n'a pas démarré | « Caméra inaccessible », « Réessayer » |
| `capture_failed` | La photo n'a pas pu être prise | « Une erreur est survenue ». « Réessayer » rouvre la caméra |
| `file_unreadable` | Une photo choisie dans la photothèque n'a pas pu être lue, ou un fichier de photo manquait à l'envoi | « Fichier non reconnu ». « Réessayer » ramène à l'écran |
| `http_<status>`, tout autre code | Toute autre erreur de l'API | « Une erreur est survenue ». « Réessayer » renvoie les mêmes photos |

Quand le contrôle de la session qui ouvre le parcours échoue avec une erreur
de l'API qui n'est ni un code `session_…` ni `insecure_api_url`, le
parcours signale `session_invalid`. De nouveaux codes peuvent s'ajouter :
gardez un cas par défaut quand vous testez `code`.

## Apparence et langue

### `Appearance`

Votre apparence pour le parcours, sur toutes les offres. Le logo, les textes
et la forme des boutons viennent de la personnalisation de la console
(Entreprise).

| Champ | Type | Description |
|---|---|---|
| `colors` | [`AppearanceColors`](#appearancecolors)`?` | Les couleurs du thème clair, et du thème sombre quand `darkColors` n'est pas fixé |
| `darkColors` | `AppearanceColors?` | Les couleurs du thème sombre |
| `fontFamily` | `String?` | Une famille de polices que votre application déclare (`UIAppFonts`) ; la graisse la plus proche des deux du parcours (normale 400, medium 500) est utilisée. Non fixé : Figtree, embarquée par le SDK. Introuvable : la police du système |
| `headingFontFamily` | `String?` | Les titres des écrans ; `fontFamily` si non fixé |

`init(colors:darkColors:fontFamily:headingFontFamily:)`, chaque argument
valant `nil` par défaut.

### `AppearanceColors`

Chaque champ est une [`RGBA`](#rgba)`?` ; une couleur omise garde celle de
VerifNer. `init` les prend toutes, chacune à `nil` par défaut.

| Champ | Sert à |
|---|---|
| `accent` | Boutons, progression, sélection, guides de la caméra |
| `onAccent` | Texte et icônes sur l'accent. Par défaut : blanc ou presque noir, selon la clarté de l'accent |
| `background` | L'écran |
| `surface` | Cartes, conseils, champs |
| `border` | Contours des cartes et des champs |
| `text` | Titres et texte courant |
| `textSecondary` | Texte d'aide sous les titres |
| `textMuted` | Indications, légendes |

Vos couleurs s'appliquent par-dessus la couleur de la personnalisation de la
console.

### `RGBA`

Une couleur sRGB : `red`, `green`, `blue`, `alpha`, chacun un `Double` de 0
à 1. `init(red:green:blue:alpha:)` (valeurs bornées, `alpha` vaut 1 par
défaut) et `init(rgb:alpha:)` depuis `0xRRGGBB` : `RGBA(rgb: 0x2E5BFF)`.

### `ThemeChoice`

`enum ThemeChoice: String` : `light`, `dark`, `auto` (celui du téléphone).

### `Lang`

`enum Lang: String` : `fr`, `en`. Les textes du parcours existent en
français et en anglais ; le français fait foi.

### `Branding`

La personnalisation de la console (Entreprise), lue avec la session : vous
ne la créez pas, [`ClientSession`](#clientsession) la porte. Tous les champs
sont facultatifs.

| Champ | Description |
|---|---|
| `color` | `#RRGGBB` : boutons, progression, sélection, accents. Toute autre valeur est ignorée |
| `radius` | `pill`, `soft` ou `square` |
| `theme` | `light` ou `dark` |
| `logo` | Une URL `data:image/…;base64,` ou un lien `https://`, affiché en haut de l'écran d'accueil. Tout le reste n'est pas affiché. Sans logo, l'initiale de `appName` ; sans personnalisation, une illustration |
| `titleColor` | Les titres dans `color` |
| `showWelcome` | Afficher l'écran d'accueil |
| `showProgress` | Afficher la barre de progression |
| `showSecured` | Afficher « Sécurisé par VerifNer » |
| `appName` | Nom public, dans la phrase de consentement et sur le dernier écran |
| `privacyUrl` | La politique de confidentialité de l'organisation, liée depuis la phrase de consentement quand elle est en `https://` |
| `welcomeTitle`, `welcomeHelp`, `start` | Remplacent le titre, la ligne d'aide et le bouton de l'écran d'accueil |

## Documents et selfie

### `DocumentType`

`enum DocumentType: String` : `cni` (une carte d'identité avec un verso),
`cniOld` (valeur brute `cni_old` : l'ancienne carte nigérienne d'une seule
page, sans verso ni puce, envoyée comme une `cni`), `passport` (la page de
données). `wire` est la valeur de l'API.

### `Side`

`enum Side: String` : `front` (le côté du portrait), `back`.

### `FaceModel`

D'où vient le détecteur de visage du selfie.

| Cas | Description |
|---|---|
| `builtin` | La cascade fournie dans le paquet ; aucun téléchargement. Par défaut |
| `url(URL)` | Une cascade téléchargée depuis cette adresse, abandonnée après 10 s |
| `off` | Pas de détecteur : le selfie ne contrôle que la netteté et la lumière |

La caméra demande un seul visage, assez près, centré dans l'ovale. Une
cascade qui ne se charge pas retire simplement les contrôles du visage.

### `Direction`

`enum Direction: String` : `left`, `right`, `up`, du point de vue de la
personne (`left` va vers son épaule gauche).

### `LivenessBurst`

Ce qui part avec le selfie dans le champ `liveness` : `challenge:
[Direction]` (tel que les images le montrent) et `frames: [String]` (de
petits JPEG en base64, dans l'ordre de prise). `init(challenge:frames:)`.
Envoyé seulement avec un selfie et au moins trois images.

## Utilisation sans interface

Pour les applications qui construisent leurs propres écrans. Le parcours
utilise ces mêmes appels.

### `VerifNerClient`

Les routes à jeton client d'une session. `final class`, `Sendable`.

```swift
let vn = VerifNerClient(apiUrl: URL(string: "https://api.verifner.com")!,
                        sessionId: sessionId, clientToken: clientToken)

let session = try await vn.session()                          // mode, statut, personnalisation, entraînement
let issue = await vn.precheck(front, document: .cni, side: .front)  // .ok, un problème, ou nil
let key = await vn.mrzKey(back)                               // la clé de la puce, ou nil

let upload = Task {
    try await vn.verify(
        UploadFiles(front: front, back: back, selfie: selfie),  // ImageFile : des JPEG sur le disque
        options: UploadOptions(
            onProgress: { f in },                              // de 0 à 1, sur n'importe quel thread
            onRetry: { attempt, reason in }                    // .network ou .busy
        )
    )
}
// upload.cancel() arrête l'envoi et ses nouveaux essais : verify lève .aborted.
switch try await upload.value {
case let .sent(result): _ = result?.verdict                   // nil : envoyé, réponse perdue
case let .failed(status, error): _ = (status, error.code)
}
```

| Membre | Description |
|---|---|
| `init(apiUrl: URL, sessionId: String, clientToken: String)` | `apiUrl` est l'origine de l'API. Une version release n'accepte que `https://` ; `http://` marche en debug |
| `sessionId: String` | L'identifiant de la session |
| `session() async throws -> ClientSession` | `GET /v1/sessions/:id/client`. Lève `VerifNerError.api` quand l'API refuse (`session_expired`, `unauthorized`…, ou `insecure_api_url` avec le statut 0 avant tout envoi), `.network` quand elle est injoignable, `.aborted` quand la tâche est annulée |
| `precheck(_:document:side:onTimeout:) async -> PrecheckAnswer?` | Le contrôle de la photo : `.ok`, un problème, ou `nil` en cas d'échec. Un conseil seulement, jamais conservé ni facturé. Abandonne après 7 s et appelle `onTimeout` |
| `mrzKey(_ image: ImageFile) async -> MrzKey?` | La clé d'accès à la puce, lue par l'API sur la photo qui montre la MRZ (la page de données d'un passeport, le verso d'une carte). `nil` quand elle n'a pas pu être lue avec certitude, après 10 s, ou en cas d'échec : demandez-la alors à la personne |
| `verify(_:options:) async throws -> VerifyOutcome` | `POST /v1/sessions/:id/verify` avec les photos. Renvoie `.sent` ou `.failed` ; lève `.network` quand rien n'est passé et `.aborted` quand la tâche est annulée |

`verify` réessaie après une connexion coupée ou une erreur 5xx (1 s, puis
2 s : trois essais en tout) et ne réessaie jamais une 4xx. Tant que l'API
répond 503 (très sollicitée), il attend environ 5 s et réessaie, six essais
en tout (environ 30 s). Il n'a pas de limite de temps fixe, car une
connexion lente peut prendre des minutes et aboutir quand même : un essai
est abandonné quand il n'envoie rien pendant 30 s, ou au bout de 5 minutes
en tout. Si un nouvel essai trouve la session déjà terminée, l'essai
précédent est passé et seule sa réponse s'est perdue : `verify` renvoie
`.sent(nil)`. Envoyez des JPEG d'environ 1600 px sur le grand côté, comme
le parcours. Le client ne supprime jamais les fichiers que vous lui donnez.

### `ClientSession`

Ce que renvoie `session()`.

| Membre | Type | Description |
|---|---|---|
| `id` | `String` | L'identifiant de la session (`ses_…`) |
| `mode` | [`SessionMode`](#sessionmode) | Réel ou test |
| `status` | [`SessionStatus`](#sessionstatus) | Où en est la session |
| `documentType` | `DocumentType?` | Le document demandé par votre serveur, ou `nil`. Le parcours ne le lit pas : imposez le document avec l'option `documentType` |
| `expiresAt` | `Date?` | Quand le jeton client cesse de marcher |
| `training` | `Bool` | L'organisation autorise VerifNer à garder une copie pseudonymisée du document ; la phrase de consentement le dit |
| `branding` | [`Branding`](#branding)`?` | La personnalisation de la console, pour une application Entreprise |

### `SessionMode`

`enum SessionMode: String` : `live` (facturé, images conservées selon le
réglage de l'organisation), `test` (gratuit, images jamais conservées).

### `SessionStatus`

`enum SessionStatus: String` : `pending` (en attente des photos),
`completed`, `expired` (après ses 15 minutes), `unknown` (un statut que
cette version ne connaît pas).

### `UploadFiles`

Ce qu'envoie un envoi. `init(front:back:selfie:chip:liveness:)`, tous sauf
`front` à `nil` par défaut.

| Champ | Type | Description |
|---|---|---|
| `front` | [`ImageFile`](#imagefile) | Le côté du portrait, ou la page de données d'un passeport |
| `back` | `ImageFile?` | L'autre côté d'une carte |
| `selfie` | `ImageFile?` | Le visage de la personne |
| `chip` | [`ChipData`](#chipdata)`?` | La puce, envoyée dans le champ `chip` |
| `liveness` | [`LivenessBurst`](#livenessburst)`?` | Envoyé dans le champ `liveness` quand il y a un selfie et au moins trois images |

### `UploadOptions`

Le comportement d'un envoi. Chaque champ est facultatif ; `nil` veut dire
la valeur par défaut. Les callbacks peuvent arriver sur n'importe quel
thread.

| Champ | Type | Défaut | Description |
|---|---|---|---|
| `onProgress` | `(@Sendable (Double) -> Void)?` | | La part envoyée, de 0 à 1 |
| `onRetry` | `(@Sendable (Int, RetryReason) -> Void)?` | | Avant chaque nouvel essai : l'essai qui a échoué, et pourquoi |
| `attempts` | `Int?` | 3 | Essais après une connexion coupée ou une 5xx autre que 503 |
| `busyAttempts` | `Int?` | 6 | Essais tant que l'API répond 503 |
| `stallTimeout` | `TimeInterval?` | 30 s | Combien de temps un essai peut ne rien envoyer avant d'être abandonné |
| `responseTimeout` | `TimeInterval?` | aucun | Une fois tout envoyé, combien de temps attendre la réponse. Par défaut seul `maxUploadTime` compte, car « envoyé » veut dire « remis à la pile réseau du téléphone » |
| `maxUploadTime` | `TimeInterval?` | 5 min | La durée maximale d'un essai, envoi et réponse compris |
| `retryDelay` | `TimeInterval?` | 1 s | Première attente après un échec réseau, doublée à chaque fois |
| `busyWait` | `TimeInterval?` | 5 s | Attente après une 503, à 20 % près |

Pour arrêter un envoi, annulez la tâche qui attend `verify`.

### `VerifyOutcome`

Comment un envoi s'est terminé.

| Cas | Description |
|---|---|
| `sent(VerificationResult?)` | Les photos sont passées. `nil` : elles sont passées mais la réponse s'est perdue ; votre serveur a le verdict |
| `failed(status: Int, error: APIError)` | L'API a refusé l'envoi, ou n'a pas pu le prendre. `status` vaut 0 quand rien n'a été envoyé (`insecure_api_url`, ou `file_unreadable` quand un fichier de photo manque) |

### `APIError`

Une erreur renvoyée par l'API : `code` (par exemple `session_expired`, ou
`http_<status>` quand l'API n'en a pas donné) et `message` (en anglais, pour
les journaux ; jamais montré à la personne). `init(code:message:)`. Sa
`description` ne montre que le code.

### `VerifNerError`

Ce que lèvent `session()` et `verify`.

| Cas | Description |
|---|---|
| `network(timedOut: Bool)` | L'API est restée injoignable, après tous les essais. `timedOut` : le dernier essai n'a rien envoyé trop longtemps ou a dépassé sa limite |
| `api(code: String, status: Int, message: String)` | L'API a répondu une erreur. `status` vaut 0 quand rien n'a été envoyé |
| `aborted` | La tâche a été annulée |

`code` vaut `network`, le code de l'API, ou `aborted`.

### `RetryReason`

`enum RetryReason` : `network` (la connexion a été coupée, ou une 5xx autre
que 503), `busy` (503 : la session est toujours ouverte).

### `PrecheckAnswer`

Ce qu'a vu le contrôle de la photo : `ok`, `notADocument`, `wrongSide`,
`cutOff`, `obstructed`, `glare`, `illegible`. `wire` est l'`issue` de l'API
(`nil` pour `ok`).

### `ImageFile`

Une image locale : `url` (une URL de fichier), `width` et `height` en
pixels quand on les connaît, `mirrored` (inversée gauche-droite par rapport
aux photos de la caméra). `init(url:width:height:mirrored:)`.

## Puce NFC

Mise en place et étape de la puce dans le parcours : [docs/nfc.md](nfc.md)
(en anglais).

### `NfcPolicy`

`enum NfcPolicy: String`, l'option `nfc`.

| Cas | Description |
|---|---|
| `off` | Pas d'étape de puce. Par défaut |
| `optional` | La puce est lue quand le téléphone le peut ; la personne peut continuer sans elle. Un téléphone sans lecteur saute l'étape |
| `required` | Aucun moyen de l'éviter ; un téléphone qui ne peut pas lire de puce ne peut pas finir : « Ce téléphone ne peut pas lire la puce » |

La CNI papier n'a pas de puce : jamais d'étape de puce pour elle.

### `NfcState`

`enum NfcState: String` : `ready`, `disabled` (Android seulement),
`unavailable` (pas de lecteur).

### `ChipReading`

Le protocole d'un lecteur de puce : `NFCChipReader`, ou une imitation dans
vos tests.

| Membre | Description |
|---|---|
| `availability: NfcState` | Si ce téléphone peut lire une puce maintenant |
| `read(_ key: MrzKey, readPortrait: Bool, onProgress:) async throws -> ChipData` | Attend le document, ouvre sa puce avec `key` (PACE quand la puce le propose, sinon BAC) et lit EF.SOD, EF.DG1 et, avec `readPortrait`, EF.DG2. Lève `ChipReadError` ; annuler la tâche termine la lecture avec `.cancelled`. `onProgress` est appelé depuis n'importe quel thread, jamais après le retour de `read` |
| `read(_ key: MrzKey, onProgress:) async throws -> ChipData` | La même chose, avec le portrait |

### `NFCChipReader`

Dans la bibliothèque `VerifNerNFC`. Le lecteur sur CoreNFC et
NFCPassportReader ; iOS affiche sa propre feuille pendant la lecture.

| Membre | Description |
|---|---|
| `init(lang: Lang? = nil)` | `lang` : la langue de la feuille d'iOS ; `nil` suit l'appareil |
| `static var isAvailable: Bool` | Si cet appareil lit les puces NFC (un iPhone 7 ou plus récent ; jamais un iPad ni le simulateur) |
| `availability` | `.ready` ou `.unavailable` : iOS n'a pas d'interrupteur NFC |
| `read(_:readPortrait:onProgress:)` | Comme dans [`ChipReading`](#chipreading). Une lecture à la fois dans une application |

### `ChipReadProgress`

L'avancement d'une lecture : `step` ([`ChipReadStep`](#chipreadstep)) et
`fraction` (de 0 à 1 dans l'étape). `init(_:_:)`.

### `ChipReadStep`

`enum ChipReadStep: String` : `waiting` (le document), `access` (ouverture
de la puce avec la clé), `sod`, `dg1`, `dg2` (le portrait, l'essentiel du
temps), `done`.

### `ChipReadError`

Une lecture qui s'est arrêtée : `code` ([`ChipReadError.Code`](#chipreaderrorcode))
et `message` (en anglais, pour les journaux ; jamais ce que contient la
puce). `init(_:_:)`.

### `ChipReadError.Code`

| Cas | Ce qui s'est passé | Ce qu'affiche l'étape de la puce du parcours |
|---|---|---|
| `tagLost` | Le téléphone a bougé | « Le téléphone a bougé. Réessayez sans bouger. » |
| `accessDenied` | La puce a refusé la clé MRZ : un numéro ou une date mal lus ou mal saisis | « La puce a refusé ces informations. Corrigez-les puis réessayez. », et de nouveau le formulaire de la clé |
| `notADocumentChip` | Une carte bancaire ou de transport, pas un document de voyage | « Ce n'est pas la puce d'un passeport ou d'une carte d'identité. » |
| `cancelled` | La personne a fermé la feuille, la tâche a été annulée, ou la feuille a expiré | Rien ; la personne peut recommencer |
| `unavailable` | Pas de lecteur NFC | `.optional` : l'étape est sautée. `.required` : « Ce téléphone ne peut pas lire la puce » |
| `busy` | Une autre lecture est en cours dans l'application | « La puce n'a pas pu être lue. Réessayez. » |
| `failed` | Tout le reste | « La puce n'a pas pu être lue. Réessayez. » |

Après trois lectures manquées (fermer la feuille ne compte pas), l'étape dit
« La puce ne se lit pas » et, avec `.optional`, fait de « Continuer sans la
puce » le bouton principal ; avec `.required`, elle conseille de déplacer le
téléphone ou de retirer sa coque.

### `ChipData`

Ce que renvoie une lecture, les fichiers intacts en base64 : `sod`, `dg1`,
`dg2` (`nil` sans le portrait), et `accessProtocol`
([`AccessProtocol`](#accessprotocol)`?`, non renseigné sur iOS).
`init(sod:dg1:dg2:accessProtocol:)`. Sa `description` et son miroir ne
montrent jamais les valeurs.

### `AccessProtocol`

`enum AccessProtocol: String` : `pace`, `bac`.

### `MrzKey`

La clé d'accès à la puce imprimée dans la MRZ : `documentNumber` (tel
qu'imprimé, sans les caractères de remplissage), `dateOfBirth` et
`dateOfExpiry` (`AAMMJJ`).

| Membre | Description |
|---|---|
| `init(documentNumber:dateOfBirth:dateOfExpiry:) throws` | Lève `MrzKeyError.invalidField` en nommant le champ qui n'est pas au format MRZ |
| `static func fromMrz(_ lines: [String]) throws -> MrzKey` | Depuis des lignes MRZ : TD3 (passeport, 2×44) ou TD1 (carte d'identité, 3×30), numéros TD1 longs compris |

Sa `description` et son miroir ne montrent jamais les valeurs.

### `MrzKeyError`

`invalidField(String)` (nomme le champ, jamais sa valeur), `unknownShape`
(ni 2×44 ni 3×30), `incompleteDocumentNumber` (un numéro TD1 long sans sa
suite).

## `VerifNerSDK`

`VerifNerSDK.version` : la version de ce paquet, telle qu'étiquetée dans le
dépôt (`"0.1.0-alpha.1"`).
