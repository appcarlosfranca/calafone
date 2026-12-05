import {test} from 'node:test';import assert from 'node:assert/strict';import {themes} from '../src/themes.mjs';
function L(h){const a=h.slice(1).match(/../g).map(x=>parseInt(x,16)/255).map(v=>v<=0.04045?v/12.92:((v+0.055)/1.055)**2.4);return a[0]*.2126+a[1]*.7152+a[2]*.0722;}
const contrast=(a,b)=>(Math.max(L(a),L(b))+.05)/(Math.min(L(a),L(b))+.05);
test('sete temas com contraste textual mínimo WCAG AA',()=>{assert.equal(themes.length,7);for(const t of themes){for(const [a,b] of [[t.text,t.bg],[t.text,t.surface],[t.muted,t.bg],[t.muted,t.surface],[t.onAccent,t.accent],[t.accent,t.surface],[t.danger,t.surface],[t.success,t.surface]])assert.ok(contrast(a,b)>=4.5,`${t.name}: ${a}/${b} ${contrast(a,b)}`);}});
