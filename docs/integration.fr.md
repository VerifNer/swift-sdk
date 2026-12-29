# Guide d'intégration

[← README](../README.md) · [English](integration.md) · **Français**

D'une clé de test aux vérifications réelles : votre serveur ouvre une
session, votre application affiche le parcours, votre serveur lit la
décision. Chaque type et chaque membre sont dans la
[référence](reference.fr.md).

1. [Votre serveur : ouvrir une session](#étape-1--votre-serveur-ouvre-une-session)
2. [Votre application : installer le SDK](#étape-2--installer-le-sdk)
3. [Votre application : l'autorisation caméra](#étape-3--lautorisation-caméra)
4. [Votre application : afficher le parcours](#étape-4--afficher-le-parcours)
5. [Votre serveur : lire la décision](#étape-5--votre-serveur-lit-la-décision)
6. [Tester sur un vrai iPhone](#étape-6--tester-sur-un-vrai-iphone)
7. [Passer en production](#étape-7--passer-en-production)

Ensuite : [callbacks](#callbacks), [options](#options),
[couleurs et polices](#couleurs-et-polices), [langues](#langues),
[la puce du document](#la-puce-du-document-nfc),
[sans les écrans](#sans-les-écrans),
[vie privée](#vie-privée), [dépannage](#dépannage).

## Ce que fait le SDK

`VerifNerFlow` est toute la capture, dans votre application : un écran
d'accueil, le choix du document et du pays, la caméra avec des conseils de
qualité en direct, un contrôle de chaque photo, le verso d'une carte
d'identité, la puce du document si vous l'activez, le selfie avec un
mouvement de tête, puis l'envoi, avec de nouveaux essais sur un mauvais
réseau. Chaque écran d'erreur dit quoi faire ensuite. Les photos sont
recadrées et compressées sur le téléphone avant de le quitter.

Le SDK ne décide rien. L'API de VerifNer contrôle le document et le visage,
et le verdict arrive sur **votre serveur**. Trois acteurs, et une règle : **la
clé secrète reste sur votre serveur**.

1. Votre **serveur** ouvre une session avec votre clé secrète et reçoit un
   `id` de session et un `client_token`.
2. Votre **application** donne ces deux valeurs à `VerifNerFlow`, qui guide
   la personne et envoie les photos avec le jeton client.
3. Votre **serveur** lit le verdict dans le webhook ou avec
   `GET /v1/sessions/:id`, et décide de la suite pour le client.

> **Ne décidez jamais dans l'application.** Ce que l'application reçoit sert
> seulement à l'affichage : une application modifiée peut afficher n'importe
> quoi. La décision est celle que lit votre serveur.

Le même parcours existe pour [React Native](https://github.com/VerifNer/react-native-sdk)
et [Flutter](https://github.com/VerifNer/flutter-sdk), avec les mêmes écrans,
les mêmes textes et les mêmes codes d'erreur.

## Avant de commencer

| Il vous faut | Remarques |
|---|---|
| Un compte VerifNer et une **clé de test** (`vn_test_…`) | Console → Clés API. Les clés de test ne conservent jamais d'images et ne sont jamais facturées |
| Un serveur que vous contrôlez | N'importe quel langage. Il garde la clé secrète et parle à l'API VerifNer |
| Une application iOS, iOS 15 ou plus récent, compilée avec Xcode 16 ou plus récent | SwiftUI ou UIKit |
| Un vrai iPhone pour tester | Le simulateur n'a ni caméra ni NFC |

## Étape 1 : votre serveur ouvre une session

Ajoutez une route à votre serveur. Votre application l'appelle quand un
client commence une vérification.

```js
// POST /kyc/session  → { sessionId, clientToken }
app.post('/kyc/session', async (req, res) => {
  const r = await fetch('https://api.verifner.com/v1/sessions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${process.env.VERIFNER_API_KEY}`, // vn_test_… ou vn_live_…
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      reference: req.user.id, // votre propre identifiant du client, renvoyé tel quel
    }),
  });
  if (!r.ok) return res.status(502).json({ error: 'could not open a session' });
  const s = await r.json();
  // Gardez s.id avec le client : c'est ainsi que vous retrouverez le verdict.
  await db.kyc.insert({ userId: req.user.id, sessionId: s.id, status: 'pending' });
  res.json({ sessionId: s.id, clientToken: s.client_token });
});
```

- Protégez cette route comme toutes les autres de votre application (le
  client est connecté).
- Une session dure **15 minutes** et accepte **un seul** envoi réussi.
  Ouvrez-en une nouvelle à chaque tentative ; ne conservez ni ne réutilisez
  jamais un `client_token`.
- N'envoyez à l'application **que** `id` et `client_token`. La clé
  elle-même ne quitte jamais le serveur, et aucun paramètre du SDK ne
  l'accepte.
- Pour imposer le document dans l'application (le passeport seulement, par
  exemple), utilisez l'[option `documentType`](#options) du parcours.

Le serveur de l'exemple ([`example/server`](../example/server/)) fait la
même chose en Swift : `VERIFNER_API_KEY=vn_test_… swift run` dans ce
dossier.

**Sans le SDK.** La réponse à `POST /v1/sessions` contient aussi `url`, le
lien de la session vers la page de capture hébergée. Une application qui
préfère ne pas intégrer le SDK peut l'ouvrir dans le navigateur. C'est une
page web : pas de lecture de la puce NFC, et aucune des options ci-dessous.
Traitez ce lien comme le jeton client : il ouvre la session.

## Étape 2 : installer le SDK

Avec Swift Package Manager. Dans Xcode : File → Add Package Dependencies,
saisissez

```
https://github.com/VerifNer/swift-sdk
```

et ajoutez la bibliothèque `VerifNer` à la cible de votre application. Dans
un `Package.swift` :

```swift
dependencies: [
    .package(url: "https://github.com/VerifNer/swift-sdk", from: "0.1.0-alpha.1"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "VerifNer", package: "swift-sdk"),
    ]),
]
```

**Tant que la première version n'est pas publiée**, il n'y a pas de version
dont dépendre : utilisez la branche `main` (Xcode : Dependency Rule → Branch
→ `main` ; `Package.swift` : `branch: "main"`). Pendant l'alpha, toute
version peut casser la précédente : lisez le [journal des
modifications](../CHANGELOG.md) avant de mettre à jour, ou fixez une version
avec `exact:`.

`VerifNer` ne dépend que des frameworks d'Apple. Le lecteur de puce est une
seconde bibliothèque, `VerifNerNFC`, que vous n'ajoutez que si vous lisez
des puces ([plus bas](#la-puce-du-document-nfc)).

## Étape 3 : l'autorisation caméra

Dans l'`Info.plist` de votre application, la phrase qu'iOS affiche la
première fois que le parcours ouvre la caméra :

```xml
<key>NSCameraUsageDescription</key>
<string>Nous utilisons la caméra pour photographier votre pièce d'identité et prendre un selfie.</string>
```

Sans elle, iOS ferme l'application quand la caméra s'ouvre.

Le SDK demande lui-même l'autorisation à la personne, la première fois que
la caméra s'ouvre. Un refus affiche « Caméra inaccessible » avec un bouton
vers la page de l'application dans les Réglages. Rien d'autre n'est
nécessaire : le micro, la position et la photothèque ne sont jamais
demandés (la [galerie](#options) passe par le sélecteur de photos du
système, qui ne demande aucune autorisation).

## Étape 4 : afficher le parcours

Donnez tout l'écran au parcours. Avec SwiftUI, `fullScreenCover` : demandez
une session à votre serveur, puis affichez `VerifNerFlow` avec elle.

```swift
import SwiftUI
import VerifNer

/// Ce que renvoie la route de votre serveur (étape 1).
struct KycSession: Decodable, Identifiable {
    let sessionId: String
    let clientToken: String
    var id: String { sessionId }
}

struct KycView: View {
    @State private var session: KycSession?
    @State private var sent = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            if sent {
                Text("Vérification envoyée. Nous vous prévenons dès qu'elle est traitée.")
            } else {
                Button("Vérifier mon identité") { Task { await open() } }
            }
            if failed { Text("Impossible de démarrer la vérification.") }
        }
        .fullScreenCover(item: $session) { s in
            VerifNerFlow(
                sessionId: s.sessionId,
                clientToken: s.clientToken,
                options: VerifNerFlowOptions(lang: .fr),
                // Les photos sont reçues. Votre serveur a le verdict.
                onComplete: { _ in sent = true },
                // Un écran d'erreur a été affiché : pour vos journaux.
                onError: { e in print("kyc", e.code) },
                // La personne s'en va : « Fermer », ou retour sur le premier écran.
                onExit: { session = nil }
            )
        }
    }

    // Demandez une session à VOTRE serveur (étape 1).
    private func open() async {
        failed = false
        do {
            var request = URLRequest(url: URL(string: "https://your.server/kyc/session")!)
            request.httpMethod = "POST"
            request.setValue("Bearer \(yourOwnUserToken)", forHTTPHeaderField: "Authorization")
            let (data, _) = try await URLSession.shared.data(for: request)
            session = try JSONDecoder().decode(KycSession.self, from: data)
        } catch {
            failed = true
        }
    }
}
```

Avec UIKit, `VerifNerViewController` est le même parcours dans un contrôleur
de vue qui se présente en plein écran et ne se ferme pas d'un glissement
vers le bas :

```swift
import UIKit
import VerifNer

final class KycViewController: UIViewController {
    func startVerification(sessionId: String, clientToken: String) {
        let flow = VerifNerViewController(
            sessionId: sessionId,
            clientToken: clientToken,
            options: VerifNerFlowOptions(lang: .fr),
            onComplete: { [weak self] _ in self?.showPending() },
            onError: { e in print("kyc", e.code) },
            onExit: { [weak self] in self?.dismiss(animated: true) }
        )
        present(flow, animated: true)
    }

    private func showPending() {
        // Votre propre état « vérification en cours » ; le parcours affiche
        // « Vérification envoyée » jusqu'à ce que la personne touche « Fermer ».
    }
}
```

Quatre points à soigner :

- **Donnez tout l'écran au parcours.** `fullScreenCover` ou
  `VerifNerViewController`, pas une pile de navigation (son geste retour
  entrerait en conflit avec celui du parcours), pas une feuille qu'un
  glissement ferme, pas une vue qui défile. Le parcours peint son propre fond
  et se tient lui-même à l'écart de la barre d'état et de l'indicateur
  d'accueil.
- **Le retour appartient au parcours.** Ses boutons retour et un glissement
  depuis le bord gauche remontent les écrans ; sur le premier écran, un
  bouton fermer (en haut à gauche, à la place du retour des écrans
  suivants) et le glissement appellent `onExit`.
- **Retirer le parcours de l'écran le termine.** Un envoi en cours s'arrête
  et les photos sont supprimées. Si l'envoi avait déjà atteint VerifNer, la
  session peut tout de même aboutir : votre serveur l'apprend comme
  d'habitude (étape 5).
- **`onComplete` veut dire « photos reçues », pas « vérifié ».** Par défaut
  la personne voit « Vérification envoyée » et, si vous donnez `onExit`, un
  bouton « Fermer ». Menez-la vers un état d'attente, et laissez votre
  serveur dire le résultat à l'application.

Le parcours lit la session une fois. Pour une nouvelle tentative, ouvrez une
nouvelle session et affichez un nouveau parcours : avec
`fullScreenCover(item:)`, chaque nouvelle session en construit un ;
ailleurs, `.id(sessionId)` le fait.

[`example/`](../example/README.md) est une application complète construite
ainsi, avec son serveur.

## Étape 5 : votre serveur lit la décision

Le verdict arrive sur votre serveur, de l'une de deux façons. En production,
utilisez le webhook ; lire la session suffit pendant le développement.

**A. Webhook (recommandé).** Ajoutez un endpoint dans la console
(Webhooks). À chaque verdict, VerifNer envoie un `POST` signé :

```js
app.post('/webhooks/verifner', express.raw({ type: 'application/json' }), async (req, res) => {
  // Vérifiez d'abord l'en-tête VerifNer-Signature : voyez le guide des webhooks.
  const event = JSON.parse(req.body);
  if (event.type === 'verification.completed') {
    const v = event.data; // { id, verdict, final_verdict, score, document_type, ... }
    await onVerdict(v.final_verdict ?? v.verdict, v);
  }
  res.sendStatus(200);
});
```

Vérifiez la signature avant de vous fier au contenu :
[guide des webhooks](https://docs.verifner.com/guides/webhooks).

**B. Lire la session.** Avec l'`id` de session gardé à l'étape 1 :

```js
const r = await fetch(`https://api.verifner.com/v1/sessions/${sessionId}`, {
  headers: { Authorization: `Bearer ${process.env.VERIFNER_API_KEY}` },
});
const s = await r.json();
// s.status : 'pending' | 'completed' | 'expired'
// s.result : null jusqu'à la fin, puis { verdict, final_verdict, score, document_type }
```

**Que faire du verdict :**

| `verdict` | Sens | Ce que vous faites |
|---|---|---|
| `verified` | Tous les contrôles sont passés (score de 0,90 ou plus) | Acceptez le client |
| `review` | Un doute (score de 0,60 à 0,89) | Une personne de votre équipe l'examine dans la console (Sessions). Sa décision arrive en `final_verdict`, dans un second webhook |
| `rejected` | Un contrôle a échoué (score sous 0,60) | Refusez, ou laissez le client réessayer avec une nouvelle session |

Quand `final_verdict` est renseigné, il remplace `verdict`. Plus de détails
dans [le verdict](https://docs.verifner.com/concepts/verdict).

## Étape 6 : tester sur un vrai iPhone

Utilisez votre **clé de test**. Rien n'est conservé ni facturé.

1. Lancez votre serveur avec `VERIFNER_API_KEY=vn_test_…`.
2. Lancez l'application sur un iPhone physique (Xcode : choisissez
   l'appareil, puis Run) et ouvrez votre écran de vérification. L'écran
   d'accueil affiche un badge « MODE TEST ».
3. Faites le parcours : document, selfie, mouvement de tête, envoi.
4. Vérifiez que votre serveur a reçu le verdict (étape 5), et que la session
   apparaît dans la console sous Sessions, en mode test.

À vérifier avant de considérer que c'est fini :

- [ ] Rien n'est caché sous la barre d'état ni sous l'indicateur d'accueil,
      et « Sécurisé par VerifNer » s'affiche sous le bouton.
- [ ] Après chaque photo du document, l'image de contrôle montre le
      document qui remplit le cadre.
- [ ] Le selfie et le mouvement de tête sont acceptés, et le parcours arrive
      à « Vérification envoyée ».
- [ ] Refuser la caméra affiche « Caméra inaccessible » avec « Ouvrir les
      réglages ».
- [ ] Couper le réseau pendant l'envoi affiche « Pas de connexion » avec
      « Réessayer », et ce nouvel essai marche.
- [ ] Une session laissée ouverte 15 minutes finit sur « Session expirée »,
      et une nouvelle session marche.
- [ ] Un glissement depuis le bord gauche revient en arrière, et sur le
      premier écran quitte le parcours, comme son bouton fermer.
- [ ] Avec la puce : la puce d'un vrai passeport ou d'une vraie carte
      d'identité est lue.
- [ ] Votre serveur décide à partir du webhook ou de la session, jamais à
      partir d'`onComplete`.

## Étape 7 : passer en production

1. Dans la console, acceptez les conditions pour ouvrir le mode réel
   (propriétaire ou administrateur), et vérifiez que le portefeuille prépayé
   a du solde si votre offre en demande.
2. Créez une **clé réelle** (`vn_live_…`) et mettez-la sur votre serveur à
   la place de la clé de test. Rien ne change dans l'application.
3. Faites pointer votre endpoint de webhook de production vers votre serveur
   de production.
4. Faites une vraie vérification de bout en bout avant de l'ouvrir aux
   clients.

En mode réel, une vérification avec un portefeuille vide est refusée avant
tout travail (`insufficient_balance`) ; la personne voit « Service
momentanément indisponible ».

## Callbacks

Les quatre sont facultatifs et appelés sur l'acteur principal (main actor).

| Callback | Quand | Ce que vous faites |
|---|---|---|
| `onComplete(VerificationResult?)` | Les photos sont reçues, au moment où le dernier écran s'affiche. Une fois par parcours | Menez la personne vers un état d'attente. Le résultat (`id`, `verdict`, `score`, `documentType`, `latency`, `createdAt`) sert à l'affichage |
| `onError(VerifNerFlowError)` | Chaque fois qu'un écran d'erreur s'affiche : `code` dit pourquoi, `message` est ce que la personne a lu | Journalisez `code`. Le parcours reste affiché et propose la suite possible |
| `onStep(FlowStep)` | À chaque changement d'étape, à commencer par la première | Statistiques |
| `onExit()` | La personne s'en va : le bouton fermer du premier écran, « Fermer » sur le dernier écran ou un écran d'erreur, le bouton fermer d'une puce obligatoire que ce téléphone ne peut pas lire, ou un glissement depuis le bord gauche sur le premier écran, le dernier ou un écran d'erreur | Retirez le parcours de l'écran |

- **`onComplete(nil)`** : un essai a échoué sur le réseau, et le suivant a
  trouvé la session déjà terminée. Les photos sont passées, mais leur
  réponse s'est perdue. La personne voit quand même « Vérification
  envoyée » ; votre serveur a le verdict comme d'habitude. Ne lisez jamais
  un résultat absent comme un échec.
- **`onError`** est appelé pour chaque écran d'erreur, y compris le contrôle
  de la session à l'ouverture du parcours (une session expirée affiche
  aussitôt « Session expirée »). Il n'est pas appelé pour les conseils du
  contrôle de la photo, pour une puce qui ne s'est pas lue (l'étape de la
  puce le dit elle-même), ni après que le parcours a quitté l'écran. Les
  codes sont dans la [référence](reference.fr.md#erreurs-affichées-dans-lapplication) ;
  de nouveaux peuvent s'ajouter, gardez donc un cas par défaut.
- **`onStep`** signale `intro`, `document` (aussi le choix du pays),
  `prepare` (aussi « retournez la carte » et les conseils du selfie),
  `front`, `back`, `chip`, `selfie` (avec le mouvement de tête), `review`
  (le contrôle d'une photo), `uploading`, `result` et `error`, chaque fois
  que l'étape change. Revenir en arrière signale de nouveau l'étape.
- **`onExit`** : sans lui, pas de bouton fermer sur le premier écran, pas de
  bouton « Fermer », et un glissement sur le premier écran ne fait rien ;
  votre application doit alors fermer le parcours elle-même (depuis
  `onComplete`, par exemple).

## Options

`VerifNerFlowOptions` regroupe tout le reste ; chaque champ a une valeur par
défaut.

```swift
VerifNerFlow(
    sessionId: s.sessionId,
    clientToken: s.clientToken,
    options: VerifNerFlowOptions(lang: .en, documentType: .passport, showVerdict: true)
)
```

| Option | Défaut | Ce qu'elle fait |
|---|---|---|
| `lang` | `.fr` | La langue affichée d'abord : `.fr` ou `.en`. Voyez [langues](#langues) |
| `documentType` | `nil` | `.passport` saute la page du document. `.cni` ne propose que des cartes d'identité (la personne choisit encore le pays). `nil` : la personne choisit |
| `selfie` | `true` | Demander un selfie, comparé au portrait du document |
| `theme` | `.auto` | `.light`, `.dark`, ou `.auto`, qui suit le téléphone |
| `appearance` | `nil` | Vos couleurs et vos polices : voyez [couleurs et polices](#couleurs-et-polices) |
| `showVerdict` | `false` | Afficher le verdict à la fin (vérifié, en cours d'examen, non confirmé), jamais ses raisons. Par défaut la personne voit « Vérification envoyée » |
| `autoCapture` | `false` | Les photos du document se prennent seules une fois nettes et stables. Par défaut la personne appuie sur un déclencheur qui s'allume quand la vue est bonne ; il marche de toute façon au bout de 8 s |
| `precheck` | `true` | Sur « Vérifiez la photo », VerifNer dit quoi corriger (mauvais côté, document coupé, reflet…). Un conseil, jamais bloquant. Dès qu'un contrôle reste sans réponse 7 s, les suivants sont sautés |
| `liveness` | `true` | Après le selfie, la personne tourne la tête à gauche et à droite dans un ordre au hasard pendant que la caméra prend de petites images, envoyées avec le selfie pour le contrôle de présence de l'API. Demande `selfie` |
| `faceModel` | `.builtin` | Les contrôles du visage au selfie (un seul visage, assez près, centré dans l'ovale) : `.builtin` est la cascade fournie dans le paquet, `.url(…)` en télécharge une (abandon après 10 s), `.off` ne garde que les contrôles de netteté et de lumière. Une cascade qui ne se charge pas retire simplement les contrôles du visage |
| `country` | `nil` | Le pays émetteur choisi au départ, en alpha-3 (`"SEN"`) ou alpha-2. `nil` : le Niger s'il est proposé, sinon le premier de `countries` |
| `countries` | `nil` | Les pays parmi lesquels la personne choisit, en alpha-3 ou alpha-2. `nil` : tous les pays. Le passeport est proposé pour chacun, la carte d'identité seulement là où VerifNer en lit une. Avec un seul pays, le choix n'est pas affiché |
| `flagsUrl` | `https://cdn.verifner.com/flags` | Adresse de base des drapeaux ronds (`<url>/sn.svg`), ou `nil` pour le code du pays dans un disque |
| `nfc` | `.off` | Lire la puce du document après ses photos : `.optional` ou `.required`. Demande `chipReader`. Voyez [la puce du document](#la-puce-du-document-nfc) |
| `chipReader` | `nil` | Le lecteur de puce, `NFCChipReader()` de `VerifNerNFC`. Sans lecteur, le téléphone compte comme n'en ayant pas |
| `gallery` | `false` | Proposer une photo de la photothèque pour le document (jamais le selfie), par le sélecteur de photos du système : aucune autorisation demandée. Le parcours travaille sur une copie et la supprime |

Chaque membre, avec son type, est dans la [référence](reference.fr.md#verifnerflowoptions).

## Couleurs et polices

`appearance` met le parcours aux couleurs et aux polices de votre
application, sur toutes les offres. Une couleur omise garde celle de
VerifNer ; `darkColors` remplace `colors` dans le thème sombre.

```swift
VerifNerFlowOptions(
    theme: .dark,
    appearance: Appearance(
        colors: AppearanceColors(
            accent: RGBA(rgb: 0xF5A524),        // boutons, progression, sélection, guides de la caméra
            onAccent: RGBA(rgb: 0x15120A),      // texte sur l'accent ; omis, blanc ou presque noir
            background: RGBA(rgb: 0x0C0D10),
            surface: RGBA(rgb: 0x16181D),       // cartes, conseils
            border: RGBA(rgb: 0x23262E),
            text: RGBA(rgb: 0xECEEF1),
            textSecondary: RGBA(rgb: 0x9AA1AB),
            textMuted: RGBA(rgb: 0x6F7682)
        ),
        fontFamily: "Inter",                   // une famille que votre application déclare
        headingFontFamily: "Space Grotesk"     // titres des écrans ; fontFamily si omis
    )
)
```

- **Les polices** : sans `fontFamily`, le parcours utilise Figtree, que le
  SDK embarque avec sa licence (SIL Open Font License 1.1) ; rien à ajouter
  à votre application. Votre propre famille doit être dans votre
  application et déclarée sous `UIAppFonts` (« Fonts provided by
  application ») dans l'`Info.plist`. Donnez le nom de famille tel qu'iOS le
  connaît (`UIFont.familyNames`). Le parcours utilise deux graisses, normale
  (400) pour le texte et medium (500) pour les titres et les boutons, et
  prend la graisse la plus proche de votre famille. Une famille introuvable
  laisse la police du système.
- **`theme`** : `.auto` suit l'apparence claire ou sombre du téléphone.
- **La personnalisation de la console** (offre Entreprise, réglée dans la
  console sous Personnalisation) arrive avec la session : logo, nom public,
  lien de confidentialité, textes de l'écran d'accueil, forme des boutons,
  couleur d'accent et thème. Le logo est en haut de l'écran d'accueil
  (l'initiale du nom public s'il n'y a pas de logo ; sans personnalisation,
  une illustration d'une pièce et d'un visage). Les couleurs de votre
  `appearance` s'appliquent par-dessus sa couleur ; un thème réglé là
  l'emporte sur `theme`.

## Langues

Le parcours parle français et anglais, avec les mêmes mots que les autres
SDK VerifNer ; le français fait foi. `lang` est la langue affichée d'abord.
La personne peut changer sur l'écran d'accueil. Avec SwiftUI, une nouvelle
`lang` venue de votre application change la langue d'un parcours déjà
affiché.

La feuille d'iOS affichée pendant la lecture d'une puce suit la langue du
téléphone ; `NFCChipReader(lang: .fr)` la fixe.

## La puce du document (NFC)

Les passeports et les cartes d'identité à puce portent une copie de leurs
données signée par l'État émetteur. Avec la bibliothèque `VerifNerNFC`, la
capacité NFC et deux entrées de l'`Info.plist`, ajoutez un lecteur et une
règle :

```swift
import VerifNer
import VerifNerNFC

VerifNerFlowOptions(nfc: .optional, chipReader: NFCChipReader())  // ou .required
```

Après les photos du document, le parcours lit alors la puce et l'envoie avec
les photos ; l'API vérifie la signature de l'État. `.optional` saute
l'étape sur un téléphone sans lecteur et laisse toujours la personne
continuer sans la puce ; `.required` n'offre aucun moyen de l'éviter. Jamais
pour la CNI papier, qui n'a pas de puce.

Mise en place, ce que vit la personne et utilisation sans interface :
[docs/nfc.md](nfc.md) (en anglais).

## Sans les écrans

Pour une application qui construit ses propres écrans, `VerifNerClient` fait
les mêmes appels, avec les mêmes nouveaux essais :

```swift
let vn = VerifNerClient(apiUrl: URL(string: "https://api.verifner.com")!,
                        sessionId: id, clientToken: token)
let session = try await vn.session()                       // mode, statut, personnalisation
let outcome = try await vn.verify(UploadFiles(front: front, back: back, selfie: selfie))
```

Les appels, les options d'envoi et les erreurs sont dans la
[référence](reference.fr.md#verifnerclient).

## Vie privée

- **Ce qui quitte le téléphone**, seulement vers l'API, avec le jeton client
  de la session : les photos du document (recadrées, 1600 px au plus,
  environ 300 Ko), le selfie et, avec `liveness`, jusqu'à douze petites
  images (320 px) du mouvement de tête ; avec la puce, les fichiers qui y
  sont lus, tels quels ; avec `precheck`, une copie plus petite de chaque
  photo du document, que VerifNer contrôle et ne conserve pas. Les photos
  sont redessinées à partir de leurs pixels : les métadonnées du fichier
  d'origine (la position d'une photo de la galerie, par exemple) ne sont pas
  envoyées.
- **Ce qui reste sur le téléphone** : les photos que le parcours écrit dans
  le dossier du SDK, dans le répertoire temporaire de votre application. Il
  supprime chacune dès qu'il n'en a plus besoin, et toutes quand il quitte
  l'écran ; ce qu'une application tuée en plein parcours a laissé est
  supprimé à l'ouverture du parcours suivant. Les images du mouvement de
  tête et l'aperçu de la caméra ne touchent jamais le disque. Le SDK ne
  conserve rien d'autre : ni préférences, ni trousseau, ni base de données.
- **Rien d'autre** : ni statistiques, ni rapports de plantage, ni
  identifiants de l'appareil, ni journaux. En plus de l'API, le parcours
  charge les drapeaux ronds (depuis cdn.verifner.com sauf si `flagsUrl` dit
  autre chose), une cascade de visage seulement si `faceModel` donne une
  URL, et le logo de la personnalisation de la console quand c'est un lien.
- **Consentement** : l'écran d'accueil dit à quoi servent les photos et
  renvoie vers votre politique de confidentialité quand la personnalisation
  de la console en fixe une. Si votre organisation autorise VerifNer à
  garder une copie pseudonymisée des documents pour améliorer ses modèles,
  la phrase le dit. Ce que VerifNer conserve, et combien de temps :
  [conservation des données](https://docs.verifner.com/reference/data-retention).

Comment le SDK se situe face à l'OWASP MASVS, et ce que votre application
doit faire : [security/masvs.md](security/masvs.md) (en anglais).

## Dépannage

| Ce que vous voyez | Cause | Solution |
|---|---|---|
| L'application se ferme quand la caméra s'ouvre | `NSCameraUsageDescription` manque dans l'`Info.plist` | Étape 3, puis recompilez |
| « Caméra inaccessible » avec « Ouvrir les réglages » | L'autorisation a été refusée | Le bouton ouvre les réglages de l'application |
| « Caméra inaccessible » sans bouton vers les réglages | Pas de caméra : le simulateur | Testez sur un vrai iPhone |
| « Session expirée » dès le premier écran | La session a plus de 15 minutes, ou a déjà servi | Ouvrez une nouvelle session à chaque tentative (étape 1) ; n'en réutilisez jamais |
| `session_invalid` dans `onError` | `sessionId` / `clientToken` erronés, ou `apiUrl` vise un autre environnement que la clé | Envoyez à l'application exactement ce que `POST /v1/sessions` a renvoyé, et utilisez la même API des deux côtés |
| `insecure_api_url` dans `onError` | Une version release a reçu une `apiUrl` en `http://` ; rien n'a été envoyé | Utilisez `https://api.verifner.com`. `http://` ne marche qu'en debug, pour une API locale |
| « Pas de connexion » avec une API locale en `http://` | L'iPhone n'atteint pas cette adresse (`localhost`, c'est le téléphone lui-même), ou App Transport Security a refusé le trafic en clair | Utilisez l'adresse de l'ordinateur sur le réseau ; dans l'`Info.plist` de l'application de debug, `NSAppTransportSecurity` → `NSAllowsLocalNetworking` |
| Impossible de quitter le parcours | Pas d'`onExit` | Donnez `onExit` et retirez-y le parcours de l'écran |
| Le glissement retour revient dans votre navigation au lieu du parcours | Le parcours a été poussé sur une pile de navigation | Présentez-le en plein écran (étape 4) |
| « Ce téléphone ne peut pas lire la puce » | `nfc: .required` sans `chipReader`, ou un appareil sans NFC (un iPad, le simulateur) | Passez `NFCChipReader()`, ou utilisez `.optional` |
| `No such module 'VerifNerNFC'` | La bibliothèque n'est pas ajoutée à la cible de l'application | Ajoutez `VerifNerNFC` avec `VerifNer` ([docs/nfc.md](nfc.md)) |
| Votre police ne s'affiche pas | Absente de `UIAppFonts`, ou ce n'est pas le nom de famille que connaît iOS | Vérifiez `UIFont.familyNames` |
| Le verdict n'arrive jamais sur votre serveur | Pas d'endpoint de webhook pour ce mode, ou il répond une erreur | Console → Webhooks : vérifiez l'endpoint et son journal de livraisons. Les endpoints de test et réels sont distincts |
| « Service momentanément indisponible » | Clé réelle et portefeuille vide (`insufficient_balance`) | Rechargez dans la console (Portefeuille) |

Toujours bloqué : la page Journaux de la console liste chaque appel de votre
clé et de vos sessions, avec son code d'erreur.
