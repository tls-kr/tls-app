import { expect, test } from '@playwright/test';

const app = '/exist/apps/tls-app';
const dts = `${app}/api/dts`;
const lunyu = 'KR1h0004';
const legacyBook = `https://hxwd.org/textview.html?location=${lunyu}`;
const book = `${legacyBook}&prec=0`;

test('Lunyu shortcut and DTS resolve the same passage', async ({ request }) => {
    const search = await request.get(`${app}/search.html`, {
        params: { query: ' ly  2.12 ', 'search-type': '1' },
        maxRedirects: 0,
    });
    expect(search.status()).toBe(302);
    expect(search.headers().location).toMatch(/textview\.html\?location=KR1h0004_tls_002-13a\.2&prec=0$/);

    const navigation = await request.get(`${dts}/navigation`, {
        params: { resource: legacyBook, ref: '2.12' },
    });
    expect(navigation.ok()).toBeTruthy();
    expect(navigation.headers()['content-type']).toContain('application/ld+json');
    const result = await navigation.json();
    expect(result.resource['@id']).toBe(book);
    expect(result.ref.dublinCore['dct:relation']).toEqual([
        'https://hxwd.org/textview.html?location=KR1h0004_tls_002-13a.2&prec=0',
    ]);
    const ref = result.ref.identifier;

    const document = await request.get(`${dts}/document`, { params: { resource: book, ref } });
    expect(document.ok()).toBeTruthy();
    expect(document.headers()['content-type']).toContain('application/tei+xml');
    expect(document.headers().link).toContain('rel="collection"');
    const xml = await document.text();
    expect(xml).toContain('KR1h0004_tls_002-13a.2');
    expect(xml).toContain('君子不器');
    expect(xml).not.toContain('n="2.13"');
});

test('DTS discovery, collection parents and range validation', async ({ request }) => {
    const entry = await request.get(`${dts}/`);
    expect(entry.ok()).toBeTruthy();
    expect(await entry.json()).toMatchObject({
        dtsVersion: '1.0',
        collection: expect.stringContaining('/api/dts/collection{?'),
    });

    const parents = await request.get(`${dts}/collection`, { params: { id: book, nav: 'parents' } });
    expect(parents.ok()).toBeTruthy();
    expect(await parents.json()).toMatchObject({ '@id': book, member: [{ '@id': 'KR1h' }] });

    const range = await request.get(`${dts}/document`, {
        params: { resource: book, start: '2.11', end: '2.12' },
    });
    expect(range.ok()).toBeTruthy();
    const xml = await range.text();
    expect(xml).toContain('溫故而知新');
    expect(xml).toContain('君子不器');
    expect(xml).not.toContain('n="2.13"');

    const invalid = await request.get(`${dts}/navigation`, {
        params: { resource: book, start: '2.11' },
    });
    expect(invalid.status()).toBe(400);
});

test('DTS uses TEI categories and paginates large citation trees', async ({ request }) => {
    const parents = await request.get(`${dts}/collection`, {
        params: { id: 'KR3a0136', nav: 'parents' },
    });
    expect(parents.ok()).toBeTruthy();
    expect((await parents.json()).member.map((parent: { '@id': string }) => parent['@id'])).toContain('KR3a');

    const page = await request.get(`${dts}/navigation`, {
        params: { resource: 'KR2a0001', down: -1, page: 1 },
    });
    expect(page.ok()).toBeTruthy();
    const first = await page.json();
    expect(first.member).toHaveLength(100);
    const second = await request.get(first.view.next);
    expect(second.ok()).toBeTruthy();
    const next = await second.json();
    expect(next.member[0].identifier).not.toBe(first.member[0].identifier);
    expect(next.view.previous).toBe(first.view['@id']);
});

test('generated and legacy shortcuts resolve an unnumbered section', async ({ request }) => {
    const targets = await Promise.all(['LZ 2.1', 'LAO 2.1'].map(query =>
        request.get(`${app}/search.html`, {
            params: { query, 'search-type': '1' },
            maxRedirects: 0,
        })
    ));
    for (const hit of targets) {
        expect(hit.status()).toBe(302);
        expect(hit.headers().location).toMatch(/textview\.html\?location=KR5c0057_tls_/);
    }
    expect(targets[0].headers().location).toBe(targets[1].headers().location);
});
