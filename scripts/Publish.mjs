// Optional Node 24 transport for one trusted worker publication. The journal owns retry.
import { text } from 'node:stream/consumers';

const {url, token, frame} = JSON.parse(await text(process.stdin));
const target = new URL(url);
const local = ['127.0.0.1', '[::1]'].includes(target.hostname);
if (!(target.protocol === 'wss:' || (target.protocol === 'ws:' && local))
    || target.username || target.password || !token || !frame) process.exit(1);
const timer = setTimeout(() => process.exit(1), 8000);
const socket = new WebSocket(target, {headers: {authorization: 'Bearer ' + token}});
socket.onerror = () => process.exit(1);
socket.onopen = () => socket.send(frame);
socket.onmessage = event => {
  if (event.data !== frame) process.exit(1);
  socket.onmessage = null;
  console.log('accepted');
  socket.close();
};
socket.onclose = () => clearTimeout(timer);
