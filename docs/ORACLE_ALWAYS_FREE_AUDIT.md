# Audit — Oracle Cloud Infrastructure (OCI) Always Free

Date de vérification : **2026-12-25**  
Sources officielles consultées :
- Oracle Cloud Free Tier : https://www.oracle.com/cloud/free/
- Documentation Always Free Resources : https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm
- Documentation OCI Compute / Shapes : https://docs.oracle.com/en-us/iaas/Content/Compute/References/computeshapes.htm
- FAQ Oracle Cloud Free Tier : https://www.oracle.com/cloud/free/faq/
- Régions OCI : https://docs.oracle.com/en-us/iaas/Content/General/Concepts/regions.htm

> **Règle méthodologique** : aucune ressource cloud n'a été créée et aucun test réel sur une VM Oracle n'a été exécuté depuis ce conteneur (`x86_64`). Les ressources de la **période d'essai 30 jours** (crédits promotionnels) sont **strictement exclues** de l'analyse ci-dessous : seules les ressources **Always Free permanentes** sont retenues.

---

## 1. Ressources réellement Always Free (vérifiées au 2026-12-25)

| Ressource | Quota Always Free actuel | Remarque importante |
| --- | --- | --- |
| **`VM.Standard.A1.Flex` (Ampere ARM64)** | **1 500 heures OCPU/mois** et **9 000 Go-heures/mois** → soit **2 OCPU et 12 Go RAM** en continu 24 h/24 | **⚠️ Baisse par rapport à l'ancien quota** : de nombreux anciens tutoriels mentionnent encore `4 OCPU / 24 Go` (`3 000 OCPU-h / 18 000 Go-h`). Le quota standard actuel documenté par Oracle pour les nouveaux comptes est **`2 OCPU / 12 Go`**. |
| **Bande passante réseau A1.Flex** | **~1 Gbit/s par OCPU** → **~2 Gbit/s** pour 2 OCPU | Largement suffisant pour l'audio temps réel (50 utilisateurs ≈ 7–10 Mbit/s). |
| **`VM.Standard.E2.1.Micro` (AMD x86)** | Jusqu'à **2 VM** (1/8 OCPU, 1 Go RAM, jusqu'à 480 Mbit/s) | Adaptées au **broker de jetons / signalisation** ou à un reverse proxy léger, moins adaptées au transcodage de masse. |
| **Stockage Block Volume** | **200 Go au total** (inclut les boot volumes) | Chaque boot volume consomme au minimum **47–50 Go** (soit ~100 Go restants pour 2 VM). |
| **Object Storage** | 10 Go Standard + 10 Go Archive | Optionnel pour logs/artefacts. |
| **Trafic sortant (egress)** | **10 To/mois gratuits** vers l'Internet public | Trafic entrant (**ingress**) gratuit. Au-delà de 10 To/mois : facturation standard au Go selon la zone (~0,0085 à 0,025+ $/Go). |
| **Load Balancer / NLB** | **1 instance** plafonnée à **10 Mbit/s** | Gratuit uniquement à `≤ 10 Mbit/s` ; une 2ᵉ instance ou un débit supérieur est facturé (compte PAYG). |
| **IPv4 publique** | Incluse tant qu'attachée à une VM Always Free | Les IPv4 réservées **non attachées** ou en surplus peuvent être facturées. |

### Fonctionnement 24 h/24 sans interruption
Oui : une instance `VM.Standard.A1.Flex` de **2 OCPU / 12 Go** (`2 × 744 h = 1 488 OCPU-h ≤ 1 500`, `12 × 744 h = 8 928 Go-h ≤ 9 000`) tourne **en continu tout le mois** (même sur un mois de 31 jours = 744 h) à **0 $**.

---

## 2. Règle critique de récupération des instances inactives (*Idle Reclamation*)

D'après la documentation officielle Oracle (`freetier_topic-Always_Free_Resources.htm`, vérifiée le 2026-12-25), Oracle peut **récupérer** une instance Always Free jugée inactive si, pendant **7 jours consécutifs**, **les trois conditions suivantes** sont vraies simultanément :

1. Utilisation CPU (95ᵉ percentile) **< 20 %** ;
2. Utilisation réseau **< 20 %** ;
3. Utilisation mémoire **< 20 %** *(applicable spécifiquement aux shapes `A1`)*.

**Impact concret pour une passerelle Rust** :  
Un binaire Rust économe consommant `60–300 Mo` de RAM sur `12 Go` reste très en dessous de `20 %` (`2,4 Go`) pendant les périodes de faible trafic. **Le risque de récupération sur un compte purement Free Tier est donc réel** (en cas de 7 jours quasi vides).  
*Mitigations légitimes* : ne pas compter sur cette VM comme unique point de défaillance sans sauvegarde/IaC automatisée, ou passer le compte en **Pay As You Go (PAYG)** (voir §4). *(Aucun script artificiel de gaspillage CPU n'est recommandé.)*

---

## 3. Inscription, vérification bancaire et disponibilité pour la Guinée

- **Carte bancaire obligatoire** : Oracle exige une carte de crédit ou débit valide lors de l'inscription (avec empreinte temporaire d'autorisation, sans débit pour les ressources Always Free). Les cartes **prépayées et virtuelles sont généralement refusées**.
- **Éligibilité de la Guinée** :
  - La FAQ officielle Oracle indique que le Free Tier est accessible dans les régions commerciales OCI et qu'en cas de pays/territoire non listé directement ou de blocage lors de l'inscription, il faut sélectionner une région adjacente ou contacter le support/ventes Oracle.
  - **Risque opérationnel non vérifiable sans tentative réelle** : les filtres anti-fraude automatisés d'Oracle et les exigences bancaires internationales (3D Secure, facturation internationale) rejettent fréquemment les inscriptions issues de cartes locales d'Afrique de l'Ouest. **Impossible de garantir à 100 % la validation d'une carte guinéenne** sans essai réel.
- **Région d'origine figée (*Home Region*)** : les VM Always Free doivent **obligatoirement** être créées dans la `Home Region` choisie à l'inscription (non modifiable ultérieurement).

---

## 4. Capacité Ampere A1 et Pay As You Go (PAYG)

- **Manque de capacité (`Out of host capacity`)** : fréquent sur les comptes **Free Tier purs**, surtout dans les régions populaires à 1 seul Availability Domain (`eu-paris-1`, `eu-marseille-1`, `eu-madrid-1`, `af-casablanca-1`).
- **Compte Free Tier sans PAYG** : utilisable durablement **à 0 € garanti** (aucun risque de dépassement facturé), mais soumis à la faible priorité de capacité A1 et à la règle d'inactivité de 7 jours.
- **Passage à PAYG** :
  - Donne accès au pool de capacité prioritaire (résout généralement `Out of host capacity`) et lève certaines restrictions opérationnelles.
  - Les ressources dans les limites **Always Free** (`2 OCPU / 12 Go`, `200 Go`, `10 To` egress) **restent à 0 $**.
  - **Risque financier majeur** : supprime le garde-fou automatique. Une attaque DDoS poussant l'egress > 10 To, une 2ᵉ VM, un volume > 200 Go, un Load Balancer > 10 Mbit/s ou une IPv4 orpheline sont **facturés immédiatement**. **Indispensable si PAYG** : budget Oracle avec alerte e-mail dès **1 $** + pare-feu strict + rate limiting.

---

## 5. Régions Oracle pertinentes depuis Conakry (Guinée)

| Région OCI | Code | AD | Position / routage typique depuis Conakry | Latence estimée (RTT, **à mesurer**) |
| --- | --- | :---: | --- | --- |
| France Central (Paris) | `eu-paris-1` | 1 | Corridor câble sous-marin **ACE** (atterrissement Conakry → France) | **~100–150 ms** en 4G mobile (30–50 ms cœur fibre idéal) |
| France South (Marseille) | `eu-marseille-1` | 1 | Hub majeur Méditerranée / interconnexion Afrique de l'Ouest | **~100–150 ms** en 4G mobile |
| Spain (Madrid) | `eu-madrid-1` | 1 | Transit Europe de l'Ouest | **~110–160 ms** en 4G mobile |
| Germany Central (Frankfurt) | `eu-frankfurt-1` | 3 | Meilleure capacité A1 (3 AD), transit depuis la France | **~120–170 ms** en 4G mobile |
| Morocco West (Casablanca) | `af-casablanca-1` | 1 | Géographiquement proche mais routage opérateur à vérifier impérativement | **Inconnue sans test réel** (parfois routée via Europe) |
| South Africa Central (Johannesburg) | `af-johannesburg-1` | 1 | Souvent détour par l'Europe ou liaisons multi-sauts | **~150–250 ms+** (non recommandée) |

*Note* : les chiffres ci-dessus sont des ordres de grandeur issus des mesures publiques 4G Conakry → Europe et de la topologie du câble ACE ; **aucun ping réel depuis Orange/MTN Guinée n'a été exécuté ici**. Voir le protocole de mesure dans `docs/ORACLE_PERFORMANCE_AND_SCALABILITY.md`.

---

## 6. Frais cachés et services NON inclus dans Always Free

- **Dépassement de 10 To/mois d'egress** (risque DDoS / boucle / abus si authentification faible).
- **Load Balancer > 10 Mbit/s** ou 2ᵉ instance Load Balancer.
- **Volume Block > 200 Go** ou sauvegardes payantes / performances VPU élevées.
- **IPv4 publiques réservées non attachées**.
- **Trafic inter-régions** et certains services managés (WAF avancé, NAT Gateway hors quotas, DNS avancé, certificats gérés).
- **Coûts Google Gemini API** : Oracle n'héberge que le transport ; l'usage Gemini (`gemini-4-live` ou `gemini-live-1` / `gemini-live-duplex-1`) reste facturé séparément selon la tarification Google.

---

## 7. Verdict Oracle Always Free

**Oui, techniquement**, une VM `VM.Standard.A1.Flex` (`2 OCPU / 12 Go RAM`, `10 To` egress) peut héberger gratuitement et 24 h/24 une passerelle Rust légère.  
**Réserves opérationnelles réelles** :
1. Quota actuel de **2 OCPU / 12 Go** (pas 4 / 24).
2. Risque **`Out of host capacity`** (surtout sans PAYG) et **récupération après 7 jours d'inactivité**.
3. Validation de **carte bancaire internationale depuis la Guinée** à vérifier en pratique.
4. **Absence totale de SLA** de disponibilité en Always Free (`1 AD`, pas de redondance multi-région gratuite).
