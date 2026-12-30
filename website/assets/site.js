/* Đầu trang, menu, chân trang và ngôn ngữ, dùng chung cho mọi trang.
   Chữ tiếng Anh nằm trong HTML, tiếng Việt nằm ở data-vi. Đổi ngôn ngữ thì phát sự kiện "spytify-lang". */
{
const $=s=>document.querySelector(s),$$=s=>[...document.querySelectorAll(s)],HOME=!!$('#app'),H=HOME?'':'index.html',here=(location.pathname.split('/').pop()||'').replace('.html','');
const GH='https://github.com/anhdangtutien/Spytify',TT='https://www.tiktok.com/@spytify_corpo',out='target="_blank" rel="noopener"';
const t=(en,vi,tag='span')=>`<${tag} data-vi="${vi}">${en}</${tag}>`;
const item=(href,en,vi,den,dvi,x='')=>`<a href="${href}" ${x}>${t(en,vi,'b')}${t(den,dvi)}</a>`;
const part=(i,...a)=>item(HOME?'#app':'index.html#app-'+i,...a,HOME?`data-part="${i}"`:'');
const col=(en,vi,...a)=>`<section>${t(en,vi,'h2')}${a.join('')}</section>`,arrow='<span aria-hidden="true">→</span>';
const DOWN='<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 9l7 7 7-7"/></svg>';
const OCTO='<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true"><path d="M12 2C6.48 2 2 6.58 2 12.23c0 4.52 2.87 8.35 6.84 9.7.5.1.68-.22.68-.49 0-.24-.01-.88-.01-1.73-2.78.62-3.37-1.37-3.37-1.37-.45-1.18-1.11-1.5-1.11-1.5-.91-.64.07-.63.07-.63 1 .07 1.53 1.06 1.53 1.06.9 1.57 2.35 1.12 2.92.86.09-.67.35-1.12.64-1.38-2.22-.26-4.56-1.14-4.56-5.06 0-1.12.39-2.03 1.03-2.75-.1-.26-.45-1.3.1-2.71 0 0 .84-.28 2.75 1.05A9.38 9.38 0 0 1 12 6.84c.85 0 1.71.12 2.51.35 1.91-1.33 2.75-1.05 2.75-1.05.55 1.41.2 2.45.1 2.71.64.72 1.03 1.63 1.03 2.75 0 3.93-2.34 4.8-4.57 5.05.36.32.68.94.68 1.9 0 1.37-.01 2.48-.01 2.82 0 .27.18.6.69.49A10.22 10.22 0 0 0 22 12.23C22 6.58 17.52 2 12 2Z"/></svg>';
const chat=item('#v-ask','Ask Vesper','Hỏi Vesper','Quick answers, any time.','Trả lời nhanh, lúc nào cũng được.','data-chat'),ticket=item('help.html','Send a ticket','Gửi ticket','A person replies by email.','Có người trả lời qua email.'),
 guide=item(H+'#get','Install guide','Cách cài','Steps for your device.','Từng bước cho máy của bạn.'),news=item(GH+'/releases','What’s new','Có gì mới','Notes for every version.','Ghi chú từng bản.',out),
 tiktok=`<a href="${TT}" ${out}><b>TikTok</b>@spytify_corpo</a>`,git=item(GH,'GitHub','GitHub','The app’s code.','Mã của app.',out),
 price=item('pricing.html','Pricing','Giá','Free today.','Hiện đang miễn phí.'),faq=item('faq.html','FAQ','FAQ','The usual questions.','Những câu hay được hỏi.');
$('#head').innerHTML=`<div class="hd"><a class="brand" href="${HOME?'#top':'index.html'}"><img src="assets/logo.png" width="38" height="38" alt="">Spytify</a>
 <nav class="nav" aria-label="Menu"><button type="button" data-menu="m-feat" aria-expanded="false">${t('Features','Tính năng')}${DOWN}</button><a href="pricing.html" ${here==='pricing'?'aria-current="page"':''} data-vi="Giá">Pricing</a><a href="faq.html" ${here==='faq'?'aria-current="page"':''}>FAQ</a><button type="button" data-menu="m-help" aria-expanded="false">${t('Help','Trợ giúp')}${DOWN}</button></nav>
 <a class="round" href="${GH}" ${out} aria-label="GitHub" title="GitHub">${OCTO}</a>
 <div class="lang" role="group" aria-label="Language / Ngôn ngữ"><button type="button" data-lang="en">EN</button><button type="button" data-lang="vi">VI</button></div>
 <button type="button" class="round" id="burger" data-menu="m-all" aria-expanded="false" aria-label="Menu"><svg viewBox="0 0 24 24" width="22" height="22" stroke="currentColor" stroke-width="3" stroke-linecap="round" aria-hidden="true"><path d="M4 7h16M4 12h16M4 17h16"/></svg></button>
 <div class="menu" id="m-feat" hidden><div>${col('Listen','Nghe',
   part(0,'One queue','Một hàng chờ','YouTube, SoundCloud, Audius, your files.','YouTube, SoundCloud, Audius, file của bạn.'),
   part(1,'Karaoke','Karaoke','Lyrics in time, vocals down.','Lời chạy theo bài, hạ giọng ca sĩ.'),
   part(0,'Equalizer','Chỉnh âm','Ten bands and a sleep timer.','Mười dải tần, có hẹn giờ tắt.'),
   part(0,'Crossfade','Chuyển bài mượt','No gap between songs.','Không hụt giữa hai bài.'),item(H+'#themes','Five themes','Năm theme','Black, white, glass, Christmas.','Đen, trắng, kính, Giáng sinh.'))}${col('Together and on the go','Cùng nhau và mang theo',
   part(2,'Spy Jam','Spy Jam','Chat, voice and screen sharing.','Chat, phòng thoại, chia sẻ màn hình.'),
   part(2,'Watch together','Xem chung','YouTube in sync for the room.','Cả phòng xem YouTube cùng lúc.'),
   part(3,'Phone remote','Điều khiển từ điện thoại','Run your computer over Wi-Fi.','Điều khiển máy tính qua Wi-Fi.'),
   part(3,'Playlist import','Nhập playlist','From Spotify, Deezer, YouTube Music.','Từ Spotify, Deezer, YouTube Music.'))}</div><a href="${H}#get">${t('Get Spytify','Tải Spytify')}${arrow}</a></div>
 <div class="menu" id="m-help" hidden><div>${col('Follow','Theo dõi',tiktok,git)}${col('Help','Trợ giúp',chat,ticket,guide,news)}</div><a href="help.html">${t('Open the help page','Mở trang trợ giúp')}${arrow}</a></div>
 <div class="menu" id="m-all" hidden><div>${col('Spytify','Spytify',part(0,'Features','Tính năng','What the app does.','App làm được gì.'),price,faq,tiktok,git)}${col('Help','Trợ giúp',chat,ticket,guide,news)}</div></div></div>`;
$('#foot').innerHTML=`<div class="ft">${t('Spytify, made by anhdangtutien','Spytify, làm bởi anhdangtutien')}<a href="mailto:spytifycorp@gmail.com">spytifycorp@gmail.com</a><a href="pricing.html" data-vi="Giá">Pricing</a><a href="faq.html">FAQ</a><a href="help.html" data-vi="Trợ giúp">Help</a><a href="${TT}" ${out}>TikTok</a><a href="${GH}" ${out}>GitHub</a><a href="/terms" data-vi="Điều khoản và riêng tư">Terms and privacy</a><a href="#v-ask" data-cookie>Cookies</a></div>`;

/* Menu thả */
const show=id=>{$$('.menu').forEach(m=>m.hidden=m.id!==id);$$('[data-menu]').forEach(b=>b.setAttribute('aria-expanded',b.dataset.menu===id))};
document.addEventListener('click',e=>{const b=e.target.closest('[data-menu]');if(b)return show(b.getAttribute('aria-expanded')==='true'?'':b.dataset.menu);if(e.target.closest('.menu a')||!e.target.closest('.menu'))show('')});
document.addEventListener('keydown',e=>{if(e.key!=='Escape')return;const b=$('[data-menu][aria-expanded=true]');if(b){show('');b.focus()}});

/* Ngôn ngữ */
$$('[data-vi]').forEach(e=>e._en=e.innerHTML);
function set(l){l=l==='vi'?'vi':'en';document.documentElement.lang=l;$$('[data-vi]').forEach(e=>{if(e._en!=null)e.innerHTML=l==='vi'?e.dataset.vi:e._en});$$('[data-lang]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.lang===l))}
$$('[data-lang]').forEach(b=>b.addEventListener('click',()=>{set(b.dataset.lang);try{localStorage.setItem('spytify_lang',b.dataset.lang)}catch{}dispatchEvent(new Event('spytify-lang'))}));
let saved;try{saved=localStorage.getItem('spytify_lang')}catch{}
const asked=(/[?&]lang=(vi|en)\b/.exec(location.search)||[])[1];if(asked)try{localStorage.setItem('spytify_lang',asked)}catch{}
set(asked||saved);
}
