// Shared harness: test arguments, the Lua suite runner and the source lists suites load.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import fengari from 'fengari';
import {loadTalentCatalog, talentLua} from '../lib/catalog.mjs';
import {root} from '../lib/project.mjs';
export const testArgs = process.argv.slice(2);
assert(testArgs.length === 0 || testArgs.length === 2 && testArgs[0] === '--input', 'Usage: npm test -- --input <test-map>');
export const testMapPath = testArgs.length ? path.resolve(testArgs[1]) : path.join(root, 'dist/AnyasLongNight-playtest.w3x');
console.log('Verifying test map:', testMapPath);
export const {lua, lauxlib, lualib, to_luastring, to_jsstring} = fengari;
export const talentCatalog = loadTalentCatalog();
export function suite(name, before, files, after) {
    const L = lauxlib.luaL_newstate();
    lualib.luaL_openlibs(L);
    try {
        for (const [label, source] of [['talents',talentLua(talentCatalog)],['mocks', before], ...files.flat().map(file => [file, fs.readFileSync(path.join(root, file), 'utf8')]), ['assertions', after]]) {
            let status = lauxlib.luaL_loadbuffer(L, to_luastring(source), null, to_luastring(label));
            if (status === lua.LUA_OK) status = lua.lua_pcall(L, 0, 0, 0);
            if (status !== lua.LUA_OK) throw new Error(name + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
        }
        console.log('PASS', name);
    } finally { lua.lua_close(L); }
}

// The source lists suites load, taken from build/source-order.json so a module added
// inside a group's range joins that group's suites without a second list. Every group
// keeps the bundle's order.
const sourceOrder = JSON.parse(fs.readFileSync(path.join(root, 'build/source-order.json'), 'utf8'));
function Source(name) {
    const file = sourceOrder.find(entry => entry.endsWith('/' + name + '.lua'));
    assert(file, 'Unknown source module ' + name);
    return file;
}
// The contiguous modules of source-order.json from first to last, both included.
function SourceRange(first, last) {
    const from = sourceOrder.indexOf(Source(first)), to = sourceOrder.indexOf(Source(last));
    assert(from <= to, 'Source range out of order: ' + first + '..' + last);
    return sourceOrder.slice(from, to + 1);
}

// Configuration, the shared runtime helpers and the stage content every module uses.
export const config = ['SurvivorConfig', 'SurvivorUtil', 'SurvivorStageData'].map(Source);
export const metrics = Source('SurvivorMetrics');
export const augments = SourceRange('SurvivorAugmentsData', 'SurvivorAugmentsText');
export const combat = SourceRange('SurvivorCombatStatus', 'SurvivorCombat');
export const uiModules = SourceRange('SurvivorScreenEffects', 'SurvivorUI');

export const equipment = SourceRange('SurvivorEquipmentData', 'SurvivorEquipmentRewards');
// The run lifecycle and the modules it splits out (setup choices, level rewards, chat commands).
export const lifecycle = SourceRange('SurvivorSetup', 'AnyasLongNight');
// The story and the scene engine that stages it.
export const story = SourceRange('SurvivorScene', 'SurvivorStory');
// The stage presentation and the geometry it builds.
export const stage = SourceRange('SurvivorStageGeometry', 'SurvivorStage');
