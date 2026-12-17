# À propos de l'application Rbs

* Licence : [AGPL v3](http://www.gnu.org/licenses/agpl.txt) - Copyright Région Hauts-de-France (ex Picardie), Département Essonne, Région Nouvelle Aquitaine (ex Poitou-Charente)
* Développeur(s) : ATOS, CGI, Edifice
* Financeur(s) : Région Hauts-de-France (ex Picardie), Département Essonne, Région Nouvelle Aquitaine (ex Poitou-Charente)
* Description : Application de réservation de ressources : salles et matériels.(Remote Booking System)

# Documentation technique
## Construction

<pre>
		./build.sh init clean install
</pre>

Le build tourne dans Docker (front npm + gulp, puis backend Maven). `init` génère le `.env` et le `build.compose.yaml` utilisés par les commandes suivantes.

## Déployer dans ent-core


## Configuration

Dans le fichier `deployment/rbs/conf.json.template` :


Déclarer l'application dans la liste :
<pre>
    {
      "name": "net.atos~rbs~${rbsVersion}",
      "config": {
        "main" : "net.atos.entng.rbs.Rbs",
        "port" : 8026,
        "sql" : true,
        "mongodb" : true,
        "neo4j" : true,
        "app-name" : "Réservation de ressources",
        "app-address" : "/rbs",
        "app-icon" : "rbs-large",
        "host": "${host}",
        "ssl" : $ssl,
        "auto-redeploy": false,
        "userbook-host": "${host}",
        "integration-mode" : "HTTP",
        "mode" : "${mode}"
      }
    }
</pre>


Il n'y a plus de route à déclarer : dans le springboard, Traefik envoie `/rbs` au module, que vertx-service-launcher enregistre automatiquement (préfixe tiré de `path-prefix`, ou à défaut du nom de la classe `main` en minuscules).


# Présentation du module

## Fonctionnalités

RBS est une application de gestion de réservations de ressources.
Elle permet de gérer des Ressources organisées en Types de ressources, d'effectuer des Réservations sur ces Ressources, et de consulter les Réservations.
Les permissions sont configurées sur les Types de ressources (via des partages Ent-core). Les Réservations peuvent être soumises à validations, et peuvent être ponctuelles ou périodiques.
La consultation peut se faire grâce à un Calendrier, ou grâce à une Liste des réservations.

RBS met en œuvre un comportement de recherche sur le nom des ressources, des types de ressources et sur les motifs de réservation.

## Modèle de persistance

Les données du module sont stockées dans une base PostgreSQL, dans le schéma `rbs`.
Les scripts sql se trouvent dans le dossier "src/main/resources/sql".

3 tables principales représentent le modèle relationnel applicatif :
 * `resource_type` : Types de ressources
 * `resource` : Ressources
 * `booking` : Réservations et créneaux de réservation

Les migrations créent aussi `availability` (disponibilités et indisponibilités des ressources), `notifications`, `groups`, `members`, `users` (copie locale des groupes et utilisateurs pour le partage) et `scripts` (suivi des migrations SQL appliquées).

Une Réservation ponctuelle correspond à une entrée dans la table Booking
Une Réservation périodique correspond à une entrée mère dans la table `booking` représentant la réservation, et n entrées filles dans la table `booking` correspondant aux créneaux

Les tables `resource_type` et `resource` sont liées à des tables de partage pour implémenter le fonctionnement du framework Ent-core
 * `resource_type_shares`
 * `resource_shares`


## Modèle serveur

Le module serveur utilise 6 contrôleurs :
 * `DisplayController` : Routage des vues et sécurité globale
 * `ResourceTypeController` : APIs de manipulation des Types de ressources et sécurité sur ces objets
 * `ResourceController` : APIs de manipulation des Ressources et sécurité sur ces objets
 * `BookingController` : APIs de manipulation des Réservations et sécurité sur ces objets, contrôles particuliers sur le status des Réservations et les propriétés des Ressources et Types de ressources.
 * `AvailabilityController` : APIs de gestion des disponibilités et indisponibilités d'une Ressource
 * `EventBusController` : traitements reçus sur le bus Vert.x à l'adresse `net.atos.entng.rbs`

Les contrôleurs étendent les classes du framework Ent-core exploitant les CrudServices de base.
Pour manipulations spécifiques, des classes de Service sont utilisées :
 * `ResourceTypeService` : concernant les Types de ressources
 * `ResourceService` : concernant les Ressources
 * `BookingService` : concernant les Réservations

Le module serveur met en œuvre deux évènements issus du framework Ent-core :

* `RbsRepositoryEvents` : Logique de changement d'année scolaire
* `RbsSearchingEvents` : Logique de recherche

Des jsonschemas permettent de vérifier les données reçues par le serveur, ils se trouvent dans le dossier "src/main/resources/jsonschema".

## Modèle front-end

Le modèle Front-end manipule 3 objets model :
 * `ResourceType` comprenant une Collection d'objets `Resource` de ce type
 * `Resource` comprenant une Collection d'objets `Booking`, réservations faites sur cette ressource
 * `Booking` comprenant, si c'est une Réservation périodique, un tableau d'objets `Booking` représantant les créneaux.

Il y a 2 Collections globales :
 * `model.resourceTypes` : synchronisée depuis le serveur. Sa synchronisation entraîne celles des collections de `Resource` de chaque Type de ressources. Celle des collections de `Booking` de chaque Ressource est conditionnée par la sélection de la Ressource.
 * `model.bookings` : vide, manipulée par le contôleur pour représenter les Réservations affichées selon les ressources sélectionnées et d'autres critères. Cette collection mélange les réservations et créneaux de réservations périodiques pour permettres les actions sur sélections (via la méthode `selection()`)
 
