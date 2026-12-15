'use strict';
// NikCar Fleet Control frontend regression tests. All Supabase calls are mocks.
// Run: node --test nikcar-pilot/tests/regression.test.cjs
const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const source = fs.readFileSync(path.join(__dirname, '..', 'app.js'), 'utf8');
const startup = source.lastIndexOf('(async()=>');
assert.ok(startup > 0, 'Cannot find startup IIFE boundary');
const logic = fs.readFileSync(path.join(__dirname, '..', 'modules', 'upload-retry.js'), 'utf8') + '\n' + source.slice(0, startup);
// The real startup imports a hosted SDK and accesses production services.
// Never execute that startup in these offline tests.
function harness(initialStorage={}) {
  const events = new Map();
  const root = {innerHTML: 'INITIAL', querySelectorAll(){return [];}, querySelector(){return null;}};
  const toast = {remove(){},textContent: '', classList: {add(){}, remove(){}}};
  const netStatus={hidden:true,textContent:''};
  const storageData = {...initialStorage};
  const themeButtons=[];
  const storage = {
    getItem: k => storageData[k] ?? null,
    setItem: (k,v) => {storageData[k] = String(v);},
    removeItem: k => {delete storageData[k];}
  };
  let dirty = false, online = true;
  const navigatorMock={get onLine(){return online;}};
  const doc = {
    body:{style:{}},documentElement: {lang: 'uk',dataset:{}}, visibilityState: 'visible',
    getElementById: k => k === 'root' ? root : k === 'network-status' ? netStatus : toast,
    addEventListener(k, fn) {
      const handlers = events.get(k) || [];
      handlers.push(fn);
      events.set(k, handlers);
    },
    querySelector: selector => selector.startsWith('form[') && dirty ? {dataset: {dirty:'1'}} : null,
    querySelectorAll: selector => selector==='[data-action="toggle-theme"]' ? themeButtons : []
  };
  const win = {
    NIKCAR_SUPABASE: {url: 'https://mock.supabase.co', publishableKey: 'mock', redirectUrl: 'https://nikcar-cloud-pilot.onrender.com/'},
    addEventListener(k,fn){const handlers=events.get('win:'+k)||[];handlers.push(fn);events.set('win:'+k,handlers);}, confirm: () => true, scrollTo(){}
  };
  function FormDataMock(form) {this.get = k => form.values?.[k] ?? null;}
  const factory = new Function('document','window','location','localStorage','sessionStorage','navigator','FormData','setTimeout','clearTimeout','crypto',
    logic + '\nreturn {setUser:x=>user=x,setMe:x=>me=x,setClient:x=>{sb=x;if(!sb.channel)sb.channel=()=>({on(){return this},subscribe(){return this}})},setRecords:x=>records={...emptyRecords(),...x},' +
    'get:()=>({user,me,records,page,loadVersion,carEditor}),load,mutation,click:clickAction,docs:documentsPage,requestsPage,' +
    'authErrorMessage,clear:clearAccountState,setRecovery:x=>setRecoveryMode(x),getRecovery:()=>({active:recoveryMode,notice:authNotice,isError:authNoticeIsError}),getTheme:()=>theme,themeControl,themeLogin:authPage,themeHeader:()=>layout("", "Test")};');
  const app = factory(doc, win, {hash:'',search:''},storage,storage,navigatorMock,FormDataMock,()=>0,()=>{},{randomUUID:()=> 'mock-file'});
  async function fire(k, event) {
    if(event.target)event.target.dataset ??= {};
    if(k==='submit'){event.target.matches ??= ()=>false; event.target.classList ??= {contains:()=>false};}
    for(const fn of events.get(k) || []) await fn(event);
  }
  return {app,root,doc,events,fire,setDirty:x=>{dirty=x;},setOnline:x=>{online=x;},addThemeButton:b=>themeButtons.push(b),getSavedTheme:()=>storageData['nikcar-theme'],netStatus,toast};
}
const owner = {id:'o1',role:'owner',access:'active',full_name:'Owner'};
const driver = {id:'d1',role:'driver',access:'candidate',full_name:'Driver'};
function records(extra={}) {
  return {cars:[],rental_requests:[],chat_messages:[],sos_requests:[],profiles:[],
    driver_documents:[],announcements:[],payment_claims:[],repair_jobs:[],repair_parts:[],
    expense_entries:[],...extra};
}
function mockDb(profile, tables={}) {
  return {from: table => ({
    select(){return this;},order(){return this;},limit(){return this;},eq(){return this;},
    maybeSingle:async()=>({data:profile,error:null}),
    then(resolve,reject){return Promise.resolve({data:tables[table] || [],error:null}).then(resolve,reject);}
  })};
}
const microtasks = async () => {for(let n=0;n<160;n++)await Promise.resolve();};

test('auth errors distinguish email SMTP failure from ordinary sign-in throttling', () => {
  const {app} = harness();
  assert.match(app.authErrorMessage({status:429}), /Забагато запитів/);
  assert.match(app.authErrorMessage({status:500,code:'unexpected_failure'}, 'reset'), /Листа відновлення не надіслано/);
  assert.doesNotMatch(app.authErrorMessage({status:500}, ''), /SMTP/);
});

test('background refresh updates records without resetting unsaved form', async () => {
  const h = harness();
  h.app.setUser({id:'u1'});
  h.app.setMe(owner);
  h.app.setClient(mockDb(owner, {cars:[{id:'car1',model:'Logan',plate:'ABC123',status:'free',daily_rate:800}]}));
  h.setDirty(true);
  await h.app.load({preserveDraft:true});
  assert.equal(h.root.innerHTML,'INITIAL');
  assert.equal(h.app.get().records.cars.length,1);
  await h.app.load();
  assert.notEqual(h.root.innerHTML,'INITIAL');
});

test('successful mutation still redraws when a background load supersedes its refresh', async () => {
  const h=harness();
  const resolvers=[];
  const client={from:()=>({
    select(){return this;},order(){return this;},limit(){return this;},eq(){return this;},
    maybeSingle(){return new Promise(resolve=>resolvers.push(resolve));},
    then(resolve,reject){return Promise.resolve({data:[],error:null}).then(resolve,reject);}
  })};
  h.app.setClient(client);
  h.app.setUser({id:'u1'});
  h.app.setMe(owner);
  h.app.setRecords(records());
  h.setDirty(true);
  const mutation=h.app.mutation(Promise.resolve({error:null,data:null}),'saved');
  await microtasks();
  assert.equal(resolvers.length,1);
  const background=h.app.load({preserveDraft:true});
  assert.equal(resolvers.length,2);
  resolvers[0]({data:owner,error:null});
  await mutation;
  assert.equal(h.root.innerHTML,'INITIAL');
  resolvers[1]({data:owner,error:null});
  await background;
  assert.notEqual(h.root.innerHTML,'INITIAL');
});

test('role or access demotion redraws immediately even if an old form is dirty', async () => {
  const h=harness();
  h.app.setUser({id:'u1'});
  h.app.setMe(owner);
  const blocked={id:'o1',role:'driver',access:'blocked',full_name:'Owner'};
  h.app.setClient(mockDb(blocked));
  h.setDirty(true);
  await h.app.load({preserveDraft:true});
  assert.notEqual(h.root.innerHTML,'INITIAL');
  assert.equal(h.app.get().me.access,'blocked');
});

test('typing marks forms dirty so background updates preserve them', async () => {
  const h = harness();
  const form = {dataset:{}};
  await h.fire('input',{target:{id:'phone',closest:()=>form}});
  assert.equal(form.dataset.dirty,'1');
  const selectForm = {dataset:{}};
  await h.fire('change',{target:{id:'status',closest:s=>s==='form'?selectForm:null,matches:()=>false}});
  assert.equal(selectForm.dataset.dirty,'1');
});

test('double-click confirming a payment sends only one RPC and unlocks afterward', async () => {
  const h = harness();
  let release, count=0;
  const pending = new Promise(resolve=>{release=resolve;});
  const client=mockDb(owner);
  client.rpc=async()=>{count++;await pending;return {data:null,error:null};};
  h.app.setClient(client);
  h.app.setUser({id:'u1'});
  h.app.setMe(owner);
  h.app.setRecords(records({payment_claims:[{id:'p1',status:'declared',amount:900,driver_id:'d1'}]}));
  const button={dataset:{action:'confirm-payment',id:'p1'},disabled:false,isConnected:true};
  const evt={target:{closest:()=>button}};
  await h.fire('click',evt);
  await h.fire('click',evt);
  // Opposite decision on the same payment must share the same in-flight lock.
  const rejecting={dataset:{action:'reject-payment',id:'p1'},disabled:false,isConnected:true};
  await h.fire('click',{target:{closest:()=>rejecting}});
  assert.equal(count,1);
  assert.equal(button.disabled,true);
  release();
  await microtasks();
  assert.equal(button.disabled,false);
});

test('driver document buttons show exactly the selected driver', async () => {
  const h = harness();
  h.app.setMe(owner);
  h.app.setUser({id:'u1'});
  h.app.setClient(mockDb(owner));
  h.app.setRecords(records({profiles:[driver,{id:'d2',role:'driver',access:'candidate',full_name:'Another Driver'}]}));
  await h.app.click({dataset:{action:'driver-docs',id:'d2'}});
  const text=h.app.docs();
  assert.match(text,/Another Driver/);
  assert.doesNotMatch(text,/<strong>Driver<\/strong>/);
  assert.match(text,/all-driver-docs/);
  await h.app.click({dataset:{action:'all-driver-docs'}});
  assert.match(h.app.docs(),/<strong>Driver<\/strong>/);
});

test('signed-out account data is discarded', () => {
  const h = harness();
  h.app.setUser({id:'u1'});
  h.app.setMe(owner);
  h.app.setRecords(records({profiles:[driver],cars:[{id:'c1'}]}));
  h.app.clear();
  assert.equal(h.app.get().me,null);
  assert.equal(h.app.get().records.profiles.length,0);
  assert.equal(h.app.get().records.cars.length,0);
});

test('missing database records keep role-based empty-state pages renderable', async () => {
  const h=harness();
  h.app.setMe(owner);
  h.app.setUser({id:'u1'});
  h.app.setClient(mockDb(owner));
  await h.app.load();
  assert.match(h.root.innerHTML,/shell/);
  assert.equal(h.app.get().records.cars.length,0);
});

test('offline banner appears without replacing the login form and disappears on reconnect', async () => {
 const h=harness();
 h.setOnline(false);
 await h.fire('win:offline',{});
 assert.equal(h.netStatus.hidden,false);
 assert.match(h.netStatus.textContent,/Немає інтернету/);
 assert.equal(h.root.innerHTML,'INITIAL');
 h.setOnline(true);
 await h.fire('win:online',{});
 assert.equal(h.netStatus.hidden,true);
 assert.equal(h.root.innerHTML,'INITIAL');
});

test('offline form submit neither sends a request nor discards user input', async () => {
 const h=harness();
 h.setOnline(false);
 let loginCalls=0;
 h.app.setClient({auth:{signInWithPassword:async()=>{loginCalls++;return {error:null}}}});
 const form={id:'auth-form',dataset:{},values:{email:'driver@example.com',password:'not-a-real-password'},isConnected:true,
  querySelector:()=>({disabled:false})};
 await h.fire('submit',{target:form,preventDefault(){}});
 assert.equal(loginCalls,0);
 assert.equal(form.dataset.submitting,'0');
 assert.equal(h.root.innerHTML,'INITIAL'); // No re-render: the existing form and its input values stay intact.
 assert.match(h.toast.textContent,/інтернету|дію/i);
});

test('offline protected owner action is refused before invoking the server', async () => {
 const h=harness();
 h.app.setUser({id:'u1'});h.app.setMe(owner);
 h.app.setRecords(records({payment_claims:[{id:'p1',status:'declared',amount:500}]}));
 let calls=0;
 h.app.setClient({rpc:async()=>{calls++;return {error:null}}});
 h.setOnline(false);
 const button={dataset:{action:'confirm-payment',id:'p1'},disabled:false,isConnected:true};
 await h.fire('click',{target:{closest:()=>button}});
 assert.equal(calls,0);assert.equal(button.disabled,false);
 assert.match(h.toast.textContent,/Немає інтернету/);
});

test('failed database document save removes exactly the newly uploaded orphan', async () => {
 const h=harness(); h.app.setUser({id:'u1'});h.app.setMe(driver);
 let uploaded=[],removed=[],saved=[];
 h.app.setClient({
  storage:{from:bucket=>({
   upload:async (path,blob)=>{uploaded.push({bucket,path});return {error:null};},
   remove:async paths=>{removed.push(paths);return {error:null};}
  })},
  from:table=>({insert:async row=>{saved.push({table,row});return {error:new Error('DB rejected row')};}})
 });
 const input={id:'document-input',dataset:{docKind:'passport_1',car:''},files:[{size:100,type:'image/jpeg'}],
  matches:selector=>selector==='input[type="file"][data-doc-kind]',disabled:false,closest:()=>null};
 await h.fire('change',{target:input});
 assert.equal(uploaded.length,1);
 assert.equal(saved.length,1);
 assert.equal(removed.length,1);
 assert.deepEqual(removed[0],[uploaded[0].path]);
 assert.equal(uploaded[0].bucket,'nikcar-driver-docs');
 assert.equal(saved[0].row.driver_id,driver.id);
 assert.match(h.toast.textContent,/DB rejected row/);
 assert.equal(input.disabled,false);
});

test('document upload failure never deletes another file', async () => {
 const h=harness(); h.app.setUser({id:'u1'});h.app.setMe(driver);
 let removed=0;
 h.app.setClient({storage:{from:()=>({
  upload:async()=>({error:new Error('Upload rejected')}),
  remove:async()=>{removed++;return {error:null};}
 })}});
 const input={id:'document-input',dataset:{docKind:'passport_1',car:''},files:[{size:50,type:'image/jpeg'}],
  matches:selector=>selector==='input[type="file"][data-doc-kind]',disabled:false,closest:()=>null};
 await h.fire('change',{target:input});
 assert.equal(removed,0);
 assert.match(h.toast.textContent,/Upload rejected/);
});

test('offline document upload never reaches private storage', async () => {
 const h=harness();h.app.setUser({id:'u1'});h.app.setMe(driver);h.setOnline(false);
 let uploads=0;
 h.app.setClient({storage:{from:()=>({upload:async()=>{uploads++;return {error:null}}})}});
 const input={id:'document-input',dataset:{docKind:'passport_1',car:''},files:[{size:100,type:'image/jpeg'}],
  matches:selector=>selector==='input[type="file"][data-doc-kind]',disabled:false,closest:()=>null};
 await h.fire('change',{target:input});
 assert.equal(uploads,0);
 assert.match(h.toast.textContent,/Немає інтернету/);
});

test('successful recovery updates password and confirms sign-out before showing success', async () => {
 const h=harness();
 h.app.setUser({id:'recovery-user'});
 h.app.setMe(owner);
 h.app.setRecords(records({profiles:[driver],cars:[{id:'c1'}]}));
 h.app.setRecovery(true);
 let updates=0,logouts=0;
 h.app.setClient({auth:{
  updateUser:async({password})=>{updates++;assert.equal(password,'secure-new-password');return {error:null};},
  signOut:async()=>{logouts++;return {error:null};}
 }});
 const form={id:'new-password-form',dataset:{},values:{password:'secure-new-password',confirm_password:'secure-new-password'},
  isConnected:true,querySelector:()=>({disabled:false})};
 await h.fire('submit',{target:form,preventDefault(){}});
 assert.equal(updates,1);assert.equal(logouts,1);
 assert.equal(h.app.get().user,null);
 assert.equal(h.app.getRecovery().active,false);
 assert.equal(h.app.get().records.profiles.length,0);
 assert.equal(h.app.getRecovery().isError,false);
});

test('recovery must not report completed logout when signOut returns an error', async () => {
 const h=harness();
 h.app.setUser({id:'recovery-user'});h.app.setMe(owner);h.app.setRecovery(true);
 let updates=0,logouts=0;
 h.app.setClient({auth:{
  updateUser:async()=>{updates++;return {error:null};},
  signOut:async()=>{logouts++;return {error:new Error('Simulated sign-out failure')};}
 }});
 const form={id:'new-password-form',dataset:{},values:{password:'secure-new-password',confirm_password:'secure-new-password'},
  isConnected:true,querySelector:()=>({disabled:false})};
 await h.fire('submit',{target:form,preventDefault(){}});
 assert.equal(updates,1);assert.equal(logouts,1);
 assert.equal(h.app.get().user.id,'recovery-user');
 assert.equal(h.app.getRecovery().active,true);
 assert.equal(h.app.getRecovery().isError,true);
 assert.match(h.app.getRecovery().notice,/Пароль змінено, але завершити сеанс не вдалося/);
 assert.match(h.root.innerHTML,/data-action="signout"/);
});

test('recovery sign-out network exception leaves the session visible with a warning', async () => {
 const h=harness();
 h.app.setUser({id:'recovery-user'});h.app.setMe(owner);h.app.setRecovery(true);
 h.app.setClient({auth:{
  updateUser:async()=>({error:null}),
  signOut:async()=>{throw new Error('network dropped');}
 }});
 const form={id:'new-password-form',dataset:{},values:{password:'secure-new-password',confirm_password:'secure-new-password'},
  isConnected:true,querySelector:()=>({disabled:false})};
 await h.fire('submit',{target:form,preventDefault(){}});
 assert.equal(h.app.getRecovery().active,true);
 assert.equal(h.app.getRecovery().isError,true);
 assert.equal(h.app.get().user.id,'recovery-user');
});

test('password update error does not attempt logout or pretend password was changed', async () => {
 const h=harness();
 h.app.setUser({id:'recovery-user'});h.app.setMe(owner);h.app.setRecovery(true);
 let logouts=0;
 h.app.setClient({auth:{
  updateUser:async()=>({error:{code:'weak_password',message:'weak password'}}),
  signOut:async()=>{logouts++;return {error:null};}
 }});
 const form={id:'new-password-form',dataset:{},values:{password:'secure-new-password',confirm_password:'secure-new-password'},
  isConnected:true,querySelector:()=>({disabled:false})};
 await h.fire('submit',{target:form,preventDefault(){}});
 assert.equal(logouts,0);
 assert.equal(h.app.getRecovery().active,true);
 assert.equal(h.app.getRecovery().isError,true);
 assert.doesNotMatch(h.app.getRecovery().notice,/Пароль змінено/);
});

test('light theme is the default with moon icon on the login screen', () => {
 const h=harness();
 assert.equal(h.app.getTheme(),'light');
 assert.equal(h.doc.documentElement.dataset.theme,'light');
 assert.match(h.app.themeControl(),/aria-pressed="false"/);
 assert.match(h.app.themeControl(),/aria-label="Темна тема"/);
 assert.match(h.app.themeControl(),/M20\.8 14\.1/);
 assert.match(h.app.themeLogin(),/data-action="toggle-theme"/);
});

test('sun and moon switcher updates theme without rerendering or losing typed forms', async () => {
 const h=harness();h.setDirty(true);
 const button={innerHTML:'',attrs:{},setAttribute(k,v){this.attrs[k]=v;}};
 h.addThemeButton(button);
 const previous=h.root.innerHTML;
 await h.app.click({dataset:{action:'toggle-theme'}});
 assert.equal(h.app.getTheme(),'dark');
 assert.equal(h.getSavedTheme(),'dark');
 assert.equal(h.doc.documentElement.dataset.theme,'dark');
 assert.equal(button.attrs['aria-pressed'],'true');
 assert.equal(button.attrs['aria-label'],'Світла тема');
 assert.match(button.innerHTML,/circle cx="12"/);
 assert.equal(h.root.innerHTML,previous);
 await h.app.click({dataset:{action:'toggle-theme'}});
 assert.equal(h.app.getTheme(),'light');
 assert.equal(h.getSavedTheme(),'light');
 assert.equal(button.attrs['aria-pressed'],'false');
 assert.match(button.innerHTML,/M20\.8 14\.1/);
 assert.equal(h.root.innerHTML,previous);
});

test('saved dark theme persists on app reload and is accessible in English', () => {
 const h=harness({'nikcar-theme':'dark','nikcar-lang':'en'});
 assert.equal(h.app.getTheme(),'dark');
 assert.equal(h.doc.documentElement.dataset.theme,'dark');
 assert.match(h.app.themeLogin(),/aria-label="Light theme"/);
 assert.match(h.app.themeLogin(),/aria-pressed="true"/);
 h.app.setUser({id:'theme-user',email:'test@example.com'});h.app.setMe(owner);
 assert.match(h.app.themeHeader(),/data-action="toggle-theme"/);
});

test('invalid saved theme does not break interface and falls back to light', () => {
 const h=harness({'nikcar-theme':'malformed'});
 assert.equal(h.app.getTheme(),'light');
 assert.match(h.app.themeLogin(),/aria-pressed="false"/);
});

test('dark palette covers navigation, account forms, banners and mobile layout', () => {
 const css=fs.readFileSync(path.join(__dirname,'..','style.css'),'utf8');
 const html=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
 for(const selector of ['.sidebar','.mobilebar','.v09-auth .auth-box','.field input','.card','.tag','.banner.warning','.more-sheet']) {
  assert.ok(css.includes(selector),selector+' missing');
 }
 assert.match(css,/:root\[data-theme="dark"\]/);
 assert.match(css,/color-scheme:dark/);
 assert.match(html,/localStorage\.getItem\('nikcar-theme'\)/);
 assert.ok(html.indexOf("localStorage.getItem('nikcar-theme')") < html.indexOf('rel="stylesheet"'),'saved theme must load before CSS');
});

test('recovery email keeps the valid link and includes NikCar signature and raster logo', () => {
 const recovery=fs.readFileSync(path.join(__dirname,'..','email-templates','recovery.html'),'utf8');
 assert.equal((recovery.match(/\{\{ \.ConfirmationURL \}\}/g)||[]).length,1);
 assert.match(recovery,/С уважением, команда NikCar/);
 assert.match(recovery,/nikcar-cloud-pilot\.onrender\.com\/email-logo\.png/);
 assert.match(recovery,/Nik<span style="color:#098b7e;">Car<\/span>/);
 assert.match(recovery,/Нікому не передавайте це посилання/);
 const logo=fs.readFileSync(path.join(__dirname,'..','email-logo.png'));
 assert.equal(logo.toString('hex',0,8),'89504e470d0a1a0a','Email icon must be a PNG, not unsupported SVG');
 assert.equal(logo.readUInt32BE(16),96);
 assert.equal(logo.readUInt32BE(20),96);
});

test('NikCar Service acid-lime identity is consistent across both themes and app icon', () => {
 const css=fs.readFileSync(path.join(__dirname,'..','style.css'),'utf8');
 const icon=fs.readFileSync(path.join(__dirname,'..','icon.svg'),'utf8');
 const brand=fs.readFileSync(path.join(__dirname,'..','brand-logo.svg'),'utf8');
 const html=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
 const manifest=JSON.parse(fs.readFileSync(path.join(__dirname,'..','manifest.webmanifest'),'utf8'));
 assert.match(css,/--brand-lime:#D4ED45/i);
 assert.match(css,/:root\[data-theme="dark"\]/);
 assert.match(css,/--bg:#101116/);
 assert.match(css,/--surface:#fff/);
 assert.match(icon,/#D4ED45/i);
 assert.match(brand,/#D4ED45/i);
 const accessibility=fs.readFileSync(path.join(__dirname,'..','styles','accessibility.css'),'utf8');
 for (const asset of [css,accessibility,source,icon,brand]) {
  assert.doesNotMatch(asset,/#dfff00\b/i);
 }
 const iconLink = html.match(/href="\.\/(icon\.svg\?v=[\d.]+)"/);
 assert.ok(iconLink);
 assert.equal(manifest.icons[0].src,'/'+iconLink[1]);
 assert.match(brand,/NikCar Service/i);
 assert.match(brand,/>SERVICE</);
 assert.match(html,/style\.css\?v=\d+\.\d+\.\d+/);
 assert.equal(manifest.theme_color,'#101116');
 assert.match(source,/SERVICE · FLEET/);
});

test('light mode lime labels remain readable while dark mode retains neon accent', () => {
 const css=fs.readFileSync(path.join(__dirname,'..','style.css'),'utf8');
 assert.match(css,/:root:not\(\[data-theme="dark"\]\) \.mobilebar button\.active\{color:#405000\}/);
 assert.match(css,/:root:not\(\[data-theme="dark"\]\) \.auth-intro \.eyebrow\{color:#4c6000\}/);
 assert.match(css,/:root\[data-theme="dark"\] \.mobilebar button\.active\{color:#D4ED45\}/i);
});

test('readability pass protects readable text, mobile form sizing and keyboard focus', () => {
 const css=fs.readFileSync(path.join(__dirname,'..','style.css'),'utf8');
 const html=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
 assert.match(css,/--muted:#4b565b/);
 assert.match(css,/--muted:#c3c9c7/);
 assert.match(css,/body\{font-size:15px;line-height:1\.55/);
 assert.match(css,/\.field input,\.field select,\.field textarea\{font-size:16px\}/);
 assert.match(css,/button:focus-visible,a:focus-visible/);
 assert.match(css,/\.mobilebar button\.active\{color:#344500\}/);
 assert.match(html,/style\.css\?v=\d+\.\d+\.\d+/);
});

test('owner sees rental handover and return controls, drivers cannot perform them', () => {
 const h=harness();
 h.app.setUser({id:'owner-user',email:'owner@example.com'});h.app.setMe(owner);
 const r={id:'rental-1',car_id:'car-1',driver_id:'driver-1',status:'approved',created_at:'2026-11-08T12:00:00Z',handed_over_at:null,returned_at:null};
 h.app.setRecords({...records(),rental_requests:[r]});
 assert.match(h.app.requestsPage(),/data-action="handover-rental"/);
 h.app.setRecords({...records(),rental_requests:[{...r,handed_over_at:'2026-11-08T13:00:00Z',odometer_out_km:10000,fuel_full_out:true}]});
 assert.match(h.app.requestsPage(),/data-action="return-rental"/);
 h.app.setMe({...owner,role:'driver',id:'driver-1'});
 assert.doesNotMatch(h.app.requestsPage(),/data-action="handover-rental"|data-action="return-rental"/);
});
test('rental lifecycle SQL guards owner role, full tank, mileage and atomic car transitions', () => {
 const sql=fs.readFileSync(path.join(__dirname,'..','sql','20261108_rental_lifecycle_v1.sql'),'utf8');
 assert.match(sql,/private\.is_owner\(\)/);
 assert.match(sql,/p_full_tank is distinct from true/);
 assert.match(sql,/p_odometer<r\.odometer_out_km/);
 assert.match(sql,/status='rented' where id=r\.car_id and status='reserved'/);
 assert.match(sql,/status='free' where id=r\.car_id and status='rented'/);
 assert.match(sql,/revoke all on function public\.nikcar_return_rental/);
});

test('Supabase RLS migration denies anonymous sessions without removing existing ownership checks', () => {
 const sql=fs.readFileSync(path.join(__dirname,'..','sql','20261108_block_anonymous_sessions.sql'),'utf8');
 assert.match(sql,/AS RESTRICTIVE FOR ALL TO authenticated/i);
 assert.match(sql,/auth\.jwt\(\)->>''is_anonymous''/);
 assert.match(sql,/auth\.uid\(\)/);
 assert.match(sql,/storage\.objects/);
 for(const table of ['profiles','cars','rental_requests','payment_claims','driver_documents','repair_jobs']){
   assert.ok(sql.includes("'"+table+"'"),'Missing RLS guard for '+table);
 }
});


test('fictional photo upload smoke: accepted JPEG/PNG/WEBP are sent to private bucket and linked to driver', async () => {
 for(const [mime,extension] of [['image/jpeg','jpg'],['image/png','png'],['image/webp','webp']]){
  const h=harness();h.app.setUser({id:'test-driver-auth'});h.app.setMe({...driver,id:'test-driver-profile'});
  const uploaded=[],inserted=[];
  h.app.setClient({
   storage:{from:bucket=>({upload:async(path,file,options)=>{
    uploaded.push({bucket,path,file,options});return {error:null};
   },remove:async()=>({error:null})})},
   from:table=>({insert:async row=>{inserted.push({table,row});return {error:null}}}),
  });
  const fictionalPhoto={name:'FICTIONAL_TEST.'+extension,size:125000,type:mime};
  const input={id:'document-input',dataset:{docKind:'passport_1',car:''},files:[fictionalPhoto],
   matches:selector=>selector==='input[type="file"][data-doc-kind]',disabled:false,closest:()=>null};
  await h.fire('change',{target:input});
  assert.equal(uploaded.length,1,'one upload '+mime);
  assert.equal(uploaded[0].bucket,'nikcar-driver-docs');
  assert.equal(uploaded[0].file,fictionalPhoto);
  assert.ok(uploaded[0].path.startsWith('test-driver-auth/passport_1/'));
  assert.ok(uploaded[0].path.endsWith('.'+extension));
  assert.equal(uploaded[0].options.upsert,false);
  assert.equal(uploaded[0].options.contentType,mime);
  assert.equal(inserted.length,1);
  assert.equal(inserted[0].table,'driver_documents');
  assert.equal(inserted[0].row.driver_id,'test-driver-profile');
  assert.equal(inserted[0].row.object_path,uploaded[0].path);
  assert.equal(input.disabled,false);
 }
});

test('fictional photo upload rejects unsupported MIME, empty files and >6 MiB without contacting storage', async () => {
 for(const file of [
  {name:'fake.svg',size:500,type:'image/svg+xml'},
  {name:'empty.jpg',size:0,type:'image/jpeg'},
  {name:'oversize.jpg',size:6291457,type:'image/jpeg'},
  {name:'pretend.pdf',size:900,type:'application/pdf'}
 ]){
  const h=harness();h.app.setUser({id:'test-driver-auth'});h.app.setMe(driver);
  let calls=0;h.app.setClient({storage:{from:()=>({upload:async()=>{calls++;return {error:null}}})}});
  const input={id:'document-input',dataset:{docKind:'passport_1',car:''},files:[file],
   matches:selector=>selector==='input[type="file"][data-doc-kind]',disabled:false,closest:()=>null};
  await h.fire('change',{target:input});
  assert.equal(calls,0,file.name);
  assert.equal(input.disabled,false);
 }
});

test('document upload blocks owner impersonation before contacting storage', async () => {
 const h=harness();h.app.setUser({id:'test-owner-auth'});h.app.setMe(owner);
 let calls=0;h.app.setClient({storage:{from:()=>({upload:async()=>{calls++;return {error:null}}})}});
 const input={id:'document-input',dataset:{docKind:'passport_1',car:''},
  files:[{name:'FICTIONAL_TEST.jpg',size:15000,type:'image/jpeg'}],
  matches:selector=>selector==='input[type="file"][data-doc-kind]',disabled:false,closest:()=>null};
 await h.fire('change',{target:input});
 assert.equal(calls,0);
});


test('owner driver-access action does not prompt twice', () => {
 const branch=source.slice(source.indexOf("if(a==='set-driver-access')"),source.indexOf("if(a==='delete-announcement')"));
 assert.match(branch,/nikcar_owner_set_driver_access/);
 assert.doesNotMatch(branch,/window\.confirm/);
});

test('new-car draft survives tab rerender and mobile reload in session only', () => {
 assert.match(source,/sessionStorage\.setItem\('nikcar-car-draft:'\+user\.id/);
 assert.match(source,/sessionStorage\.getItem\('nikcar-car-draft:'\+user\.id/);
 assert.match(source,/sessionStorage\.removeItem\('nikcar-car-draft:'\+user\.id/);
 assert.match(source,/if\(form\?\.id==='new-car'\)captureNewCarDraft\(\)/);
 assert.match(source,/restoreNewCarDraft\(\);restoreOwnerUiDraft\(\)/);
 assert.doesNotMatch(source,/localStorage\.setItem\('nikcar-car-draft:/);
 const html=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
 assert.match(html,/app\.js\?v=\d+\.\d+\.\d+/);
});

test('fleet intelligence is owner-only and labels estimates accurately', () => {
 assert.match(source,/function fleetIntelligencePage\(\)/);
 assert.match(source,/if\(!isOwner\(\)\)return '';/);
 assert.match(source,/x\.status==='confirmed'/);
 assert.match(source,/не бухгалтерський прибуток/);
 assert.match(source,/peers\.length<3/);
 assert.match(source,/fleetIntelligencePage\(\)/);
});

test('fleet reminders use owner-only data and warn about missing push delivery',()=>{
 assert.match(source,/function fleetServicePage\(\)/);
 assert.match(source,/fleet_service_events/);
 assert.match(source,/Push-повідомлення ще не підключені/);
 assert.match(source,/if\(formId==='service-event'\)/);
 assert.match(source,/if\(a==='service-done'\)/);
 assert.match(source,/fleetServicePage\(\)/);
});

test('fleet evidence is owner-only, uses private storage and does not claim AI detection',()=>{
 assert.match(source,/function fleetEvidencePage\(\)/);
 assert.match(source,/if\(!isOwner\(\)\)return '';/);
 assert.match(source,/nikcar-fleet-private/);
 assert.match(source,/fleet_inspections/);
 assert.match(source,/fleet_files/);
 assert.match(source,/nikcar-damage-ai/);
 assert.match(source,/if\(formId==='fleet-file-form'\)/);
 assert.match(source,/if\(formId==='fleet-inspection-form'\)/);
 assert.match(source,/fleetEvidencePage\(\)/);
});

test('damage AI requires same-car photos and owner confirmation',()=>{
 assert.match(source,/fleet-damage-ai-form/);
 assert.match(source,/nikcar-damage-ai/);
 assert.match(source,/photos\[0\]\.car_id!==photos\[1\]\.car_id/);
 assert.match(source,/owner_decision:decision/);
 assert.match(source,/ІІ може помилятися/);
});

test('fleet service mileage uses latest inspection and AI photos exclude PDFs',()=>{
 assert.match(source,/latestInspection=\(records\.fleet_inspections/);
 assert.match(source,/effectiveKm=Math\.max/);
 assert.match(source,/test\(x\.object_path\)/);
 assert.match(source,/Для фотоогляду завантажте JPG/);
});

test('car editing saves weekly price and targets only the selected car',async()=>{
 const h=harness();h.app.setUser({id:'u1'});h.app.setMe(owner);h.app.setRecords(records({cars:[{id:'car1'}]}));
 let update,id;
 h.app.setClient({from:()=>({update(v){update=v;return this},eq(k,v){assert.equal(k,'id');id=v;return this},select(){return this},single:async()=>({error:{message:'test write blocked'}})})});
 const form={id:'edit-car-form',dataset:{},isConnected:true,values:{car_id:'car1',model:'Renault Logan',plate:'ab1234ce',rate:'5600',year:'2017',vin:'ABC',registration_certificate:'CTI 123456'},querySelector:()=>null};
 await h.fire('submit',{target:form,preventDefault(){}});
 assert.equal(id,'car1');assert.equal(update.weekly_rate,5600);assert.equal(update.daily_rate,800);assert.equal(update.plate,'AB1234CE');assert.match(h.toast.textContent,/test write blocked/);
});
test('invalid rental price never reaches database',async()=>{
 const h=harness();h.app.setUser({id:'u1'});h.app.setMe(owner);h.app.setRecords(records({cars:[{id:'car1'}]}));let calls=0;h.app.setClient({from(){calls++;throw Error('unexpected write')}});
 await h.fire('submit',{target:{id:'edit-car-form',dataset:{},isConnected:true,values:{car_id:'car1',rate:'-1'},querySelector:()=>null},preventDefault(){}});
 assert.equal(calls,0);assert.match(h.toast.textContent,/ціну оренди/);
});

test('car form routes submission even when a named field shadows form.id',async()=>{
 const h=harness();h.app.setUser({id:'u1'});h.app.setMe(owner);h.app.setRecords(records({cars:[{id:'car1'}]}));
 let written=false,prevented=false;
 h.app.setClient({from:()=>({update(){written=true;return this},eq(){return this},select:async()=>({error:{message:'expected response'}})})});
 const form={id:{tagName:'INPUT'},getAttribute:k=>k==='id'?'edit-car-form':null,dataset:{},isConnected:true,values:{car_id:'car1',model:'Renault',plate:'AA1234AA',year:'2015',rate:'5600'},querySelector:()=>null};
 await h.fire('submit',{target:form,preventDefault(){prevented=true;}});
 assert.equal(prevented,true);assert.equal(written,true);assert.equal(form.dataset.submitting,'0');
});
test('successful edit reloads saved car data and closes editor',async()=>{
 const h=harness();h.app.setUser({id:'u1'});h.app.setMe(owner);
 const tables={cars:[{id:'car1',model:'Old',plate:'AA1234AA',weekly_rate:5000,status:'free'}]};h.app.setRecords(records(tables));
 const db=mockDb(owner,tables),from=db.from;db.from=table=>{const q=from(table);q.update=patch=>{assert.equal(table,'cars');Object.assign(tables.cars[0],patch);return q};q.single=async()=>({data:tables.cars[0],error:null});return q};h.app.setClient(db);
 await h.fire('submit',{target:{id:'edit-car-form',getAttribute:()=> 'edit-car-form',dataset:{},isConnected:true,values:{car_id:'car1',model:'Renault Megane',plate:'BH1234AB',rate:'5600',year:'2016',vin:'VF123456789012345',registration_certificate:'СТІ № 123456'},querySelector:()=>null},preventDefault(){}});
 assert.equal(h.app.get().records.cars[0].model,'Renault Megane');assert.equal(h.app.get().records.cars[0].weekly_rate,5600);assert.equal(h.app.get().carEditor,null);assert.match(h.toast.textContent,/Дані авто збережено/);
});

test('Fleet submits reach their guarded handlers instead of browser navigation', async () => {
 for(const [id, klass] of [['nikcar-ai-memory-form', ''], ['', 'nikcar-debt-call-form'], ['', 'damage-upload-form']]){
  const h=harness(); let prevented=false;
  const form={id,dataset:{},isConnected:true,querySelector:()=>null,values:{},
   classList:{contains:s=>s===klass},
   matches:selector=>Boolean(klass)&&selector.split(',').includes('.'+klass)};
  await h.fire('submit',{target:form,preventDefault(){prevented=true}});
  assert.ok(prevented,id||klass);
  assert.equal(form.dataset.submitting,'0',id||klass);
 }
});

test('initial Fleet theme matches the app without a flash', () => {
 const html=fs.readFileSync(path.join(__dirname,'..','index.html'),'utf8');
 const initialScript=html.match(/<script>([\s\S]*?)<\/script>/)[1];
 for(const value of [null,'light','dark']){
  const dataset={};
  const storage={getItem:()=>value};
  const doc={documentElement:{dataset},querySelector:()=>({setAttribute(){}})};
  new Function('document','localStorage',initialScript)(doc,storage);
  assert.equal(dataset.theme,harness({'nikcar-theme':value}).app.getTheme());
 }
});
