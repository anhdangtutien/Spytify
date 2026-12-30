/* Vesper trả lời câu hỏi thường gặp trên web.
   Không gọi máy chủ và không dùng AI: so từ khoá với danh sách FAQ ngay trong trình duyệt.
   Câu hỏi và câu trả lời nằm trong assets/faq.js. */
{
const $=s=>document.querySelector(s),L=a=>a[document.documentElement.lang==='vi'?1:0];
const TERMS='/terms';

const FAQ=window.SPYTIFY_FAQ,A=window.SPYTIFY_LINKS;
const START=['install','free','sources','warning'];

/* Bỏ dấu, bỏ ký tự lạ, rồi cộng điểm theo cụm từ khớp. Cụm nhiều từ nặng điểm hơn. */
const plain=t=>' '+t.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/đ/g,'d').replace(/[^a-z0-9]+/g,' ').trim()+' ';
for(const f of FAQ)f.keys=f.k.split(',').map(k=>plain(k));
function find(text){const t=plain(text);for(const f of FAQ)if(f.q?.some(q=>plain(q)===t))return f;
 let best=null,top=0;for(const f of FAQ){let s=0;for(const k of f.keys)if(t.includes(k)){const n=k.trim().split(' ').length;s+=n*n+k.length/40}if(f.id==='hi'||f.id==='thanks')s*=.4;if(s>top){top=s;best=f}}return best}

const store={get(k,s=localStorage){try{return s.getItem(k)}catch{return null}},set(k,v,s=localStorage){try{s.setItem(k,v)}catch{}},del(k){try{localStorage.removeItem(k)}catch{}}};
/* Đoạn chat chỉ được lưu khi khách bấm Đồng ý. Mỗi dòng là {me,t} hoặc {id} để đổi ngôn ngữ vẫn đúng. */
let log=[],ok=store.get('spytify_consent');
if(ok==='yes')try{const v=JSON.parse(store.get('spytify_chat')||'[]');if(Array.isArray(v))log=v.filter(m=>m&&(typeof m.t==='string'||typeof m.id==='string')).slice(-30)}catch{}
const save=()=>{if(ok==='yes')store.set('spytify_chat',JSON.stringify(log.slice(-30)))};

const css=document.createElement('style');css.textContent=`
.v-ask{position:fixed;z-index:20;right:20px;bottom:20px;display:flex;align-items:center;gap:10px;min-height:60px;padding:4px 22px 4px 5px;border-radius:32px;border:3px solid #0b0b0b;background:#fff;color:#0b0b0b;font:700 17px/1.2 "Be Vietnam Pro",system-ui,sans-serif;cursor:pointer;transition:transform .18s cubic-bezier(.2,1.6,.4,1),bottom .2s}
.v-ask:hover{transform:translateY(-3px)}.v-ask img{width:46px;height:46px;border-radius:50%}
.v-ask.up{bottom:var(--up,20px)}
.v-box,.v-cookie{position:fixed;z-index:21;right:20px;bottom:20px;background:#fff;color:#0b0b0b;border:3px solid #0b0b0b;border-radius:24px;font:500 16px/1.5 "Be Vietnam Pro",system-ui,sans-serif;overflow:hidden}
.v-box{width:min(390px,calc(100vw - 24px));height:min(600px,calc(100dvh - 40px));display:flex;flex-direction:column}
.v-box button,.v-cookie button{font:inherit;color:inherit;cursor:pointer}
.v-top{display:flex;align-items:center;gap:10px;background:#ff4163;border-bottom:3px solid #0b0b0b;padding:8px 8px 8px 12px}
.v-top img{width:42px;height:42px;border-radius:50%;border:2px solid #0b0b0b}
.v-top b{display:block;font-size:17px;line-height:1.25}.v-top span{font-size:14px;line-height:1.3;display:block}.v-top div{margin-right:auto}
.v-top button{width:44px;height:44px;border:0;border-radius:50%;background:none;display:grid;place-items:center}.v-top button:hover{background:#0b0b0b;color:#fff}
.v-log{flex:1;overflow-y:auto;overscroll-behavior:contain;padding:14px;display:flex;flex-direction:column;gap:8px;align-items:flex-start}
.v-log p{margin:0;max-width:86%;padding:9px 14px;border-radius:18px 18px 18px 4px;background:#ffe3e8;overflow-wrap:anywhere}
.v-log p.me{align-self:flex-end;background:#0b0b0b;color:#fff;border-radius:18px 18px 4px 18px}
.v-row{display:flex;flex-wrap:wrap;gap:6px}
.v-row>*{min-height:44px;display:inline-flex;align-items:center;text-align:left;border:2px solid #0b0b0b;border-radius:22px;background:#fff;color:#0b0b0b;padding:6px 15px;font-weight:600;font-size:15px;line-height:1.3;text-decoration:none}
.v-row>*:hover{background:#0b0b0b;color:#fff}
.v-row a{background:#ff4163}
.v-in{display:flex;gap:8px;padding:10px;border-top:3px solid #0b0b0b}
.v-in input{flex:1;min-width:0;min-height:46px;border:2px solid #0b0b0b;border-radius:23px;padding:8px 16px;font:inherit;color:inherit;background:#fff}
.v-in button{width:46px;height:46px;flex:none;border:0;border-radius:50%;background:#0b0b0b;color:#fff;display:grid;place-items:center}
.v-cookie{width:min(410px,calc(100vw - 24px));padding:18px 20px 20px}
.v-cookie b{font-size:18px}.v-cookie p{margin:4px 0 14px}.v-cookie a{color:inherit;text-underline-offset:3px}
.v-cookie div{display:grid;grid-template-columns:1fr 1fr;gap:8px}
.v-cookie button{min-height:48px;border:2px solid #0b0b0b;border-radius:24px;background:#fff;font-weight:700}.v-cookie button:hover{background:#ffe3e8}
.v-ask:focus-visible,.v-box :focus-visible,.v-cookie :focus-visible{outline:3px solid #ff4163;outline-offset:2px;box-shadow:0 0 0 2px #0b0b0b}
.v-ask[hidden],.v-box[hidden],.v-cookie[hidden]{display:none}
@media(max-width:800px){.v-ask{right:12px;bottom:12px;padding:4px;}.v-ask span{display:none}.v-box,.v-cookie{right:12px;bottom:12px}.v-box{height:min(600px,calc(100dvh - 24px))}.v-ask.wait{visibility:hidden}}
@media(prefers-reduced-motion:reduce){.v-ask{transition:none}}`;document.head.append(css);

const el=(tag,cls,text)=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!=null)e.textContent=text;return e};
const X='<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18"/></svg>',UP='<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20V5m-6 6 6-6 6 6"/></svg>',BIN='<svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/></svg>';
const ask=el('button','v-ask'),box=el('section','v-box'),ck=el('section','v-cookie');ask.type='button';ask.id='v-ask';box.hidden=ck.hidden=true;box.setAttribute('role','dialog');ck.setAttribute('role','region');
ask.innerHTML='<img src="assets/vesper-face.webp" width="46" height="46" alt=""><span></span>';
box.innerHTML=`<div class="v-top"><img src="assets/vesper-face.webp" width="42" height="42" alt=""><div><b>Vesper-07</b><span></span></div><button type="button" class="v-bin">${BIN}</button><button type="button" class="v-x">${X}</button></div><div class="v-log" role="log" aria-live="polite" tabindex="0"></div><form class="v-in"><input id="v-q" maxlength="300" autocomplete="off" enterkeyhint="send"><button>${UP}</button></form>`;
ck.innerHTML='<b></b><p><span></span> <a target="_blank" rel="noopener"></a></p><div><button type="button"></button><button type="button"></button></div>';ck.querySelector('a').href=TERMS+'#privacy';
document.body.append(ask,box,ck);
const list=box.querySelector('.v-log'),input=box.querySelector('input'),byId=id=>FAQ.find(f=>f.id===id);

const chips=ids=>{const r=el('div','v-row');for(const id of ids){const b=el('button','',L(byId(id).q));b.type='button';b.onclick=()=>say(L(byId(id).q),id);r.append(b)}return r};
function links(keys,q){const r=el('div','v-row');for(const k of keys){const a=el('a','',L(A[k][0]));a.href=A[k][1];if(/^https/.test(a.getAttribute('href'))){a.target='_blank';a.rel='noopener'}a.onclick=()=>{if(k==='ticket'&&q){store.set('spytify_ask',q,sessionStorage);dispatchEvent(new Event('spytify-ask'))}if(k==='ticket'||k==='get')open(false)};r.append(a)}return r}
function draw(){list.replaceChildren(el('p','',L(['Hey, Vesper-07 here. Ask me about Spytify, or pick a question.','Chào, Vesper-07 đây. Hỏi tớ về Spytify, hoặc chọn một câu nha.'])));if(!log.length)list.append(chips(START));
 log.forEach((m,i)=>{const last=i===log.length-1;if(m.me)return list.append(el('p','me',m.t));const f=byId(m.id),q=log[i-1]?.t;
  if(!f){list.append(el('p','',L(['I don’t have an answer for that one. Send it as a ticket and a person will reply by email.','Câu này tớ chưa biết. Bạn gửi thành ticket, sẽ có người trả lời qua email.'])),links(['ticket'],q));if(last)list.append(chips(START));return}
  list.append(el('p','',L(f.a)));if(f.go)list.append(links(f.go,q));if(last&&f.more)list.append(chips(START))});
 list.scrollTop=list.scrollHeight}
function say(text,id){text=text.trim();if(!text)return;log.push({me:1,t:text},{id:id||find(text)?.id||'none'});save();draw();input.value=''}

let shown=!$('.hero')&&!$('form#f');
function place(){ask.classList.toggle('up',!ck.hidden);ask.style.setProperty('--up',ck.offsetHeight+32+'px')}
function open(on){box.hidden=!on;ask.hidden=on;if(on){ck.hidden=true;draw();input.focus({preventScroll:true})}else{cookie();ask.focus({preventScroll:true})}place()}
/* Bảng cookie hiện khi đã rời phần đầu trang, để không che nút tải */
function cookie(force){ck.hidden=!(force||(!ok&&shown))||!box.hidden;place()}
function choose(v){ok=v;store.set('spytify_consent',v);if(v==='yes')save();else store.del('spytify_chat');ck.hidden=true;place()}
const [no,yes]=ck.querySelectorAll('button');no.onclick=()=>choose('no');yes.onclick=()=>choose('yes');
ask.onclick=()=>open(true);box.querySelector('.v-x').onclick=()=>open(false);box.querySelector('.v-bin').onclick=()=>{log=[];store.del('spytify_chat');draw();input.focus()};
box.querySelector('form').addEventListener('submit',e=>{e.preventDefault();say(input.value)});
box.addEventListener('keydown',e=>{if(e.key==='Escape')open(false)});
document.addEventListener('click',e=>{const t=e.target.closest('[data-chat],[data-cookie]');if(!t)return;e.preventDefault();if('chat' in t.dataset)open(true);else{if(!box.hidden)open(false);cookie(true);no.focus({preventScroll:true})}});
const hero=$('.hero');if(hero){ask.classList.add('wait');new IntersectionObserver(e=>{const r=e[0].intersectionRatio;ask.classList.toggle('wait',r>.35);if(r<.35&&!shown){shown=true;cookie()}},{threshold:[0,.35,.36]}).observe(hero)}
addEventListener('resize',place);

function words(){ask.querySelector('span').textContent=L(['Ask Vesper','Hỏi Vesper']);ask.setAttribute('aria-label',L(['Ask Vesper','Hỏi Vesper']));box.setAttribute('aria-label',L(['Chat with Vesper','Trò chuyện với Vesper']));box.querySelector('.v-top span').textContent=L(['Answers common questions','Trả lời câu hỏi thường gặp']);
 const lab=(s,a)=>{const b=box.querySelector(s);b.setAttribute('aria-label',L(a));b.title=L(a)};lab('.v-bin',['Clear chat','Xoá đoạn chat']);lab('.v-x',['Close','Đóng']);box.querySelector('.v-in button').setAttribute('aria-label',L(['Send','Gửi']));input.placeholder=L(['Type a question','Nhập câu hỏi']);input.setAttribute('aria-label',input.placeholder);
 ck.setAttribute('aria-label','Cookies');ck.querySelector('b').textContent=L(['Cookies, briefly','Cookie, nói ngắn gọn']);ck.querySelector('span').textContent=L(['This page saves your language, theme and answer here. May it also save your chat with Vesper on this device? No ads, no tracking.','Trang này lưu ngôn ngữ, theme và câu trả lời của bạn. Cho trang lưu cả đoạn chat với Vesper trên máy này nhé? Không quảng cáo, không theo dõi.']);
 ck.querySelector('a').textContent=L(['Read more','Đọc thêm']);no.textContent=L(['No thanks','Không, cảm ơn']);yes.textContent=L(['Allow','Đồng ý']);if(!box.hidden)draw();place()}
new MutationObserver(words).observe(document.documentElement,{attributes:true,attributeFilter:['lang']});words();cookie();
window.VESPER_FIND=t=>find(t)?.id||'none';
}
