/** Bind the compiled application and public catalog to Turlo's AngularTS runtime. */
import { angular } from '../../vendor/turlo/browser/angular-ts.esm.js';
import { startLive } from '../../vendor/turlo/browser/live.js';
import * as workspace from './browser.Workspace.js';
import catalog from './catalog.json';

const resources = catalog.map(({model, table, fields}) => workspace.screen(model, table, fields));
const app = angular.module(workspace.application(), []);
app.model('catalog', () => ({ resources }));
app.controller('Workspace', ['catalog', function Workspace(catalog) {
  this.catalog = catalog;
}]);
app.component('serviceStatus', {
  template: `<p role="status" ng-bind="$ctrl.message"></p>
    <button ng-click="$ctrl.check()">Check again</button>`,
  controller: ['$http', function Status($http) {
    this.check = async () => {
      this.message = 'Checking the API…';
      try {
        const response = await $http.get('/health');
        this.message = workspace.health(response.data.status ?? '');
      } catch { this.message = workspace.health(''); }
    };
    this.check();
  }]
});
const routes = [{ name: 'home', url: '/', component: 'serviceStatus' }];
for (const resource of resources) {
  routes.push({ name: resource.state, url: resource.url, component: resource.state });
  app.component(resource.state, {
    template: `<h2 ng-bind="$ctrl.resource.model"></h2>
      <form ng-submit="$ctrl.load()">
        <label>Project <input required ng-change="$ctrl.rows = []; $ctrl.error = null" ng-model="$ctrl.project"></label>
        <label>Access token <input required ng-change="$ctrl.rows = []; $ctrl.error = null" type="password" ng-model="$ctrl.token"></label>
        <button ng-disabled="$ctrl.busy">Load records</button>
      </form>
      <p role="alert" ng-bind="$ctrl.error"></p>
      <table>
        <thead><tr><th scope="col" ng-repeat="key in $ctrl.resource.fields" ng-bind="key"></th></tr></thead>
        <tbody><tr ng-repeat="row in $ctrl.rows">
          <td ng-repeat="key in $ctrl.resource.fields" ng-bind="row[key]"></td>
        </tr></tbody>
      </table>`,
    controller: ['$http', function Listing($http) {
      this.resource = resource;
      this.load = async () => {
        if (this.busy) return;
        this.rows = [];
        this.error = '';
        const project = this.project ?? '';
        const token = this.token ?? '';
        if (!workspace.ready(project, token)) {
          this.error = 'Enter a project and access token.';
          return;
        }
        this.busy = true;
        try {
          const url = '/projects/' + encodeURIComponent(project) + '/' + resource.table;
          const response = await $http.get(url, { headers: { Authorization: 'Bearer ' + token } });
          if (workspace.current(project, token, this.project, this.token)) this.rows = response.data.data;
        } catch {
          if (workspace.current(project, token, this.project, this.token)) this.error = 'Unable to load records.';
        }
        finally { this.busy = false; }
      };
    }]
  });
}
app.router(routes);
if (!startLive(angular, document)) angular.bootstrap(document, [workspace.application()]);
