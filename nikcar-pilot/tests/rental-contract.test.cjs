const test=require('node:test');const assert=require('node:assert/strict');const fs=require('node:fs');const path=require('node:path');
const src=fs.readFileSync(path.join(__dirname,'../app.js'),'utf8');
const print=src.slice(src.indexOf('function nikcarPrintRentalContract()'),src.indexOf('function nikcarIdCardViewer('));
const docs=src.slice(src.indexOf('function documentsPage()'),src.indexOf('function requestsPage()'));
test('weekly tariff and current-week deadline',()=>{assert.match(print,/грн за календарний тиждень/);assert.match(print,/за поточний тиждень/);assert.doesNotMatch(print,/rate\+' грн за добу/);});
test('no old signature reuse',()=>{assert.match(print,/fingerprint===fingerprint/);assert.match(print,/nikcarContractSignatures.owner=null/);});
test('separate contract folder and existing authorized document action',()=>{assert.match(docs,/contractGroups/);assert.match(docs,/!contractKinds.includes\(d.kind\)/);assert.match(docs,/data-action="open-doc"/);});
test('no guessed vehicle value and required dates',()=>{assert.match(print,/vehicleValue<=0/);assert.match(print,/!rentStartValue\|\|!rentEndValue/);assert.match(print,/Заповніть і перевірте реквізити/);});
