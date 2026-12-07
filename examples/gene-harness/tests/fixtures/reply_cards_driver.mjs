// Exercise final reply placement using the compiled browser client.
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { installDom, findAll, findByClass } from './gene_editor_dom.mjs';

const { document } = installDom();
const load = name => import(pathToFileURL(join(process.argv[2], name + '.mjs')).href);
const { Client, render_block } = await load('main');
const { conversation_groups } = await load('state');
const { create_card_host, remember_reply_cards, card_observed } = await load('cards');

const host = create_card_host(() => {}, () => {}, () => {}, () => {}, () => {});
const client = Object.assign(Object.create(Client.prototype), {
  cards: host, selected: 'session', services: {}, status: {},
  expanded: [], generation: 0n, safe_ui: false,
});
const chart = {
  id: 'nvda_intraday', title: 'NVDA chart', kind: 'live', commands: false,
  definition_revision: 1n, revision: 1n, action_generation: 1n, round: 'original',
  tree: { tag: 'pre', props: {}, children: ['Original chart'] },
};
const reply = {
  id: 'final', phase: 'reply', role: 'assistant', round_id: 'later', turn: 20n,
  text: 'Here is the chart.', final: true, durable: true, truncated: false,
  reply_card_ids: [chart.id],
};

// The original turn is on an older page. The descriptor arrives separately
// from the reply record on a history snapshot.
remember_reply_cards(host, client.selected, [chart]);
const groups = conversation_groups([reply]);
assert.deepEqual(groups.map(group => group.kind), ['turn', 'block']);
const target = document.createElement('div');
render_block(client, target, groups[1].block);
const article = target.firstChild;
assert.equal(article.tagName, 'ARTICLE');
assert.match(article.textContent, /Here is the chart\..*NVDA chart/);
const attachment = findByClass(article, 'card_block');
assert.ok(attachment.textContent.includes('Original chart'));
assert.ok(findByClass(attachment, 'card_enable'), 'a snapshot must keep the normal Enable rule');

// A card push updates the attachment through its shared session/card ID.
card_observed(host, client.selected, { ...chart, revision: 2n,
  tree: { ...chart.tree, children: ['Updated chart'] } });
remember_reply_cards(host, client.selected, [chart]);
target.replaceChildren();
render_block(client, target, reply);
assert.match(target.textContent, /Updated chart/);
assert.doesNotMatch(target.textContent, /Original chart/);

// Paging the original turn into view adds its own card without a duplicate
// DOM anchor for the attachment.
render_block(client, target, { phase: 'card', card: chart });
assert.equal(findAll(target, node => node.id === 'card-nvda_intraday').length, 1);
console.log('final reply card scenarios passed');
