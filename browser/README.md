# AngularTS

Turlo stages [workspace.js](workspace.js) as the browser entry beside the
compiled [Workspace module](../templates/api/Workspace.terl.in) and the
public resource catalog. AngularTS owns the router, shared model and
component lifecycle. The application defines its screen and request
policies in Terlan. Standalone `ng-app` pages can use [auto.js](auto.js).

Turlo ships the unmodified ES module and MIT license from
`@angular-wave/angular.ts` 0.32.0. Applications import the local module through
their framework snapshot. No npm installation is required in the application.

Both entry points call `startLive` from [live.js](live.js). On a generated
live page it registers one model and controller per live view before AngularTS starts. The
controller opens a same-origin EventSource through `$sync`. A filtered list
initializes both its AngularTS model and its subscription from the escaped
`data-turlo-query` value. The first stream keeps the revision of the server
rows. A filter edit replaces only the affected subscription and allows a
new result at the same revision. The controller disposes the source on page
hide, child removal or controller destruction. On other pages the existing
AngularTS startup path runs.
