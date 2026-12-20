/** Deterministic model replay and subscription teardown independent of transport timing. */
import assert from 'node:assert/strict';
import {syncTarget,channelTarget} from '../browser/live.js';
class Feed {
  static active: Feed;
  closed = false;
  onmessage: ((event: {lastEventId: string, data: string}) => void) | null = null;
  url: string;
  constructor(url: string) { this.url = url; Feed.active = this; }
  close() { this.closed = true; }
  send(id: string, payload: unknown) {
    this.onmessage?.({lastEventId:id, data:JSON.stringify(payload)});
  }
}
Object.assign(globalThis, {EventSource: Feed});
const initial = {revision:'9007199254740992', data:{quantity:7}};
const target = syncTarget('/_turlo/live/token', initial);
const applied: unknown[] = [];
const stop = target.receive((record, options) => {
  assert.equal(options.mode,'merge');
  applied.push(record);
});
const feed = Feed.active;
const next = {revision:'9007199254740993', data:{quantity:6}};
feed.send(initial.revision, initial);
feed.send(next.revision, next);
feed.send(next.revision, next);
feed.send(initial.revision, initial);
feed.send('9007199254740994',{revision:'9007199254740994', data:{quantity:0, private:'secret'}});
feed.send('9007199254740994',{revision:'9007199254740994', data:{quantity:'0'}});
feed.send('9007199254740994',{revision:'9007199254740995', data:{quantity:0}});
feed.send('9007199254740994',null);
assert.deepEqual(applied,[{quantity:6}]);
stop();
assert.equal(feed.closed,true);
assert.equal(feed.onmessage,null);
assert.throws(() => syncTarget('https://example.com/feed', initial));
console.log('Snapshot validation, 64-bit ordering, duplicate suppression and teardown passed');

const list = syncTarget('/_turlo/live/test', {revision:'1',data:{items:[]}}, 'items', ['title','turlo_url_0']);
const pages: unknown[] = [];
const close = list.receive(data => pages.push(data));
const send = (revision:string, items:unknown[]) => Feed.active.send(revision, {revision,data:{items}});
const first = {turlo_key:'one',title:'First',turlo_url_0:'/_turlo/events/a'};
const second = {...first,turlo_key:'two',title:'Second',turlo_url_0:'/_turlo/events/b'};
send('2',[first,first]);
send('2',[{...first,private:true}]);
send('2',[{...first,turlo_url_0:'https://other.invalid/'}]);
send('2',[first,second]);
send('3',[{...first,title:123}]);
send('5',[second,first]);
send('4',[first]);
send('6',[]);
assert.deepEqual(pages,[{items:[first,second]},{items:[second,first]},{items:[]}]);
close();
console.log('Empty lists, duplicate keys, field validation, action URLs, revision gaps and removals passed');

// A queued callback may run after close. A new query can reuse the same revision.
const oldTarget = syncTarget('/_turlo/live/test', {revision:'7',data:{items:[]}}, 'items', ['title','turlo_url_0']);
const oldClose = oldTarget.receive(data => pages.push(data));
const oldFeed = Feed.active;
const queued = oldFeed.onmessage!;
oldClose();
const filtered = syncTarget('/_turlo/live/test', {revision:'7',data:{items:[]}}, 'items', ['title','turlo_url_0'], 'A & B');
const finish = filtered.receive(data => pages.push(data));
assert.equal(Feed.active.url, '/_turlo/live/test?q=A%20%26%20B');
send('7',[second]);
queued({lastEventId:'12',data:JSON.stringify({revision:'12',data:{items:[first]}})});
assert.deepEqual(pages.at(-1),{items:[second]});
assert.equal(oldFeed.closed,true);
finish();

// An initial query already has matching server rows. Retain its revision on connect.
const hydrated: unknown[] = [];
const initialList = syncTarget('/_turlo/live/test', {revision:'7',data:{items:[first]}},
  'items', ['title','turlo_url_0'], 'Café & tea', true);
const disconnect = initialList.receive(data => hydrated.push(data));
assert.equal(Feed.active.url, '/_turlo/live/test?q=Caf%C3%A9%20%26%20tea');
send('6',[]);
send('7',[second]);
assert.deepEqual(hydrated,[]);
send('8',[second]);
assert.deepEqual(hydrated,[{items:[second]}]);
disconnect();

Object.assign(globalThis,{window:new EventTarget()});
const notices: unknown[] = [];
const subscribe = channelTarget('/_turlo/channel/reserved/token','9007199254740992',['message'], data=>notices.push(data));
const one = subscribe();
const shared = Feed.active;
const two = subscribe();
assert.equal(shared,Feed.active);
const notice = (revision:string, data:unknown) => shared.send(revision,{revision,data});
notice('9007199254740993',{private:1});
notice('9007199254740993',{message:3});
notice('9007199254740993',{message:'one'});
notice('9007199254740993',{message:'repeated'});
one();
assert.equal(shared.closed,false);
shared.send('9007199254740998',{revision:'9007199254740998',reset:true});
notice('9007199254740999',{message:'two'});
assert.deepEqual(notices,[{message:'one'},{message:'two'}]);
two();
assert.equal(shared.closed,true);
assert.equal(shared.onmessage,null);
console.log('Shared channel, typed fields, replay, retention gap and last listener cleanup passed');
