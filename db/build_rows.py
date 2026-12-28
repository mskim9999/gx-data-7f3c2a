"""data.json, etf.json, sector_map.json을 DB 적재용 CSV로 바꾼다.

가치 지표와 정렬·필터 값은 index.html의 계산식을 그대로 옮겼다(화면과 DB 결과가 같도록).
쓰는 법: python db/build_rows.py <저장소 폴더> <출력 폴더>
외부 패키지 없이 표준 라이브러리만 쓴다.
"""
import csv, json, math, os, sys

ORD = {'US': 0, 'JP': 1, 'KR': 2, 'CN': 3}
PRICE_BAD = set()  # index.html과 같은 원천 오류 목록('국가|티커'). 지금은 없다


def num(v):
    return v if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) else None


def last(a):
    return a[-1] if isinstance(a, list) and a else None


def prev(a):
    return a[-2] if isinstance(a, list) and len(a) > 1 else None


def L(r, f):
    return num(last(r.get(f)))


def gt(v, x):  # JS의 v > x: null/undefined면 거짓
    return v is not None and v > x


def fix(r, sm):
    """index.html이 불러온 뒤 하는 보정과 같다. sm은 sector_map.json(업종(대) 대응표)."""
    r = dict(r)
    i = sm['ov'].get(f"{r['c']}|{r['t']}")
    if i is None and r.get('ind'):
        i = sm['map'].get(f"{r['c']}|{r['ind']}")
    if i is not None:
        r['sec'] = sm['sectors'][i]
    if r['c'] + '|' + str(r['t']) in PRICE_BAD:
        for k in ('mc', 'mcl', 'p', 'pd'):
            r.pop(k, None)
        r['pxerr'] = 1
    mcl, ta = num(r.get('mcl')), num(r.get('b_total_assets'))
    if (r['c'] == 'KR' and str(r['t'])[:1] == '9') or (r['c'] != 'US' and mcl and gt(ta, 0) and mcl / ta > 150):
        r['q'] = 1
    return r


def metrics(r):
    acur, cur = r.get('acur'), r.get('cur')
    same = not acur or acur == cur
    mc, mcl = num(r.get('mc')), num(r.get('mcl'))
    q = bool(r.get('q'))
    tt = r.get('tt') if isinstance(r.get('tt'), dict) else None
    T = lambda k: num(tt.get(k)) if tt else None
    fxr = mc / mcl if mc is not None and mcl and same else None
    krw = lambda v: None if v is None or fxr is None else v * fxr
    ratio = lambda a, b: None if a is None or b is None or b <= 0 else a / b
    ok = (not q) and mcl is not None and same
    rev, rev0 = L(r, 'a_revenue'), num(prev(r.get('a_revenue')))
    op, ni, ni0 = L(r, 'a_operating_income'), L(r, 'a_net_income_parent'), num(prev(r.get('a_net_income_parent')))
    cfo, capex, afcf = L(r, 'a_cfo'), L(r, 'a_capex'), L(r, 'a_fcf')
    assets, liab, eq = num(r.get('b_total_assets')), num(r.get('b_total_liabilities')), num(r.get('b_total_equity'))
    cash, debt, gp = num(r.get('b_cash')), num(r.get('b_total_debt')), num(r.get('b_gross_profit'))
    growth = rev / rev0 - 1 if rev is not None and rev0 is not None and rev0 > 0 else None
    eni = T('ni') if T('ni') is not None else ni
    per = mcl / eni if ok and gt(eni, 0) else None
    is_loss = ok and eni is not None and eni <= 0
    pbr = mcl / eq if ok and gt(eq, 0) else None
    v = T('rev') if T('rev') is not None else rev
    psr = mcl / v if ok and gt(v, 0) else None
    v = T('cfo') if T('cfo') is not None else cfo
    pcr = mcl / v if ok and gt(v, 0) else None
    nig = ni / ni0 - 1 if gt(ni, 0) and gt(ni0, 0) else None
    peg = per / (nig * 100) if per is not None and gt(nig, 0) else None
    roe = None if q else (ni / eq if gt(eq, 0) and ni is not None else None)
    fcfv = T('fcf') if T('fcf') is not None else afcf if afcf is not None else (cfo - capex if cfo is not None and capex is not None else None)
    fcfy = fcfv / mcl if ok and gt(mcl, 0) and fcfv is not None else None
    opm, npm, der = ratio(op, rev), ratio(ni, rev), ratio(liab, eq)
    h = lambda x: None if x is None else x * 100
    eok = lambda x: None if krw(x) is None or q else krw(x) / 100
    p = num(r.get('p'))
    a_cfo = r.get('a_cfo') if isinstance(r.get('a_cfo'), list) else None
    return {
        'id': f"{r['c']}:{r['b']}:{r['t']}", 'c': r['c'], 'b': r['b'], 't': str(r['t']), 'n': r.get('n'), 'sec': r.get('sec'), 'ind': r.get('ind') or None,
        'cur': cur, 'ord': ORD.get(r['c']), 'mc': mc, 'p': p, 'pd': r.get('pd'), 'fy_last': last(r.get('fy')), 'ny': int(num(r.get('ny'))) if num(r.get('ny')) is not None else None,
        'has_mc': mc is not None, 'has_fy': bool(r.get('fy')), 'has_tt': bool(tt), 'has_cfo': cfo is not None,
        'has_assets': assets is not None, 'has_debt': debt is not None, 'q': q, 'pxerr': bool(r.get('pxerr')),
        'per': per, 'pbr': pbr, 'psr': psr, 'pcr': pcr, 'peg': peg, 'roe': roe, 'growth': growth, 'opm': opm, 'npm': npm,
        'nig': nig, 'fcfy': fcfy, 'der': der, 'is_loss': is_loss, 'eni_ok': ok and eni is not None,
        'k_price': p * mc / mcl if p is not None and mc is not None and mcl else None,
        'k_rev': krw(rev), 'k_op': krw(op), 'k_ni': krw(ni), 'k_cfo': krw(cfo), 'k_capex': krw(capex), 'k_fcf': krw(fcfv),
        'k_afcf': krw(afcf), 'k_assets': krw(assets), 'k_liab': krw(liab), 'k_equity': krw(eq), 'k_cash': krw(cash),
        'k_debt': krw(debt), 'k_gp': krw(gp), 'k_tt_rev': krw(T('rev')), 'k_tt_op': krw(T('op')), 'k_tt_ni': krw(T('ni')),
        'k_tt_cfo': krw(T('cfo')), 'k_tt_capex': krw(T('capex')), 'k_tt_fcf': krw(T('fcf')),
        'tt_bs': tt.get('bs') if tt else None, 'tt_pe': tt.get('pe') if tt else None,
        'cf_per': per, 'cf_pbr': pbr, 'cf_psr': psr, 'cf_pcr': pcr, 'cf_peg': peg, 'cf_roe': h(roe), 'cf_opm': h(opm),
        'cf_npm': h(npm), 'cf_g': h(growth), 'cf_nig': h(nig), 'cf_cfo': eok(cfo), 'cf_fcf': eok(fcfv), 'cf_fcfy': h(fcfy),
        'cf_cfni': None if q else ratio(cfo, ni), 'cf_cfyr': sum(1 for x in a_cfo if gt(num(x), 0)) if a_cfo is not None else None,
        'cf_der': h(der), 'cf_mc': None if mc is None else mc / 1e6, 'cf_rev': eok(rev), 'cf_ni': eok(ni),
        'pf_lowper': per is not None and per < 10, 'pf_roe': roe is not None and roe >= 0.15,
        'pf_grow': growth is not None and growth >= 0.2, 'pf_opm': opm is not None and opm >= 0.2,
        'pf_loss': op is not None and op < 0, 'pf_fcfneg': cfo is not None and cfo < 0,
        'pf_netcash': cash is not None and debt is not None and cash > debt, 'pf_ttm': bool(tt), 'pf_noann': not r.get('fy'),
        'r': json.dumps(r, ensure_ascii=False, separators=(',', ':')),
    }


COLS = None


def cell(v):
    if v is None:
        return ''
    if isinstance(v, bool):
        return 't' if v else 'f'
    if isinstance(v, float):
        return repr(v)
    return v


def main(src, out):
    os.makedirs(out, exist_ok=True)
    d = json.load(open(os.path.join(src, 'data.json'), encoding='utf-8'))
    sm = json.load(open(os.path.join(src, 'sector_map.json'), encoding='utf-8'))
    rows = [dict(metrics(fix(r, sm)), seq=i) for i, r in enumerate(d['rows'])]
    cols = list(rows[0].keys())
    with open(os.path.join(out, 'companies.csv'), 'w', encoding='utf-8', newline='') as f:
        w = csv.writer(f)
        w.writerow(cols)
        for r in rows:
            w.writerow([cell(r[k]) for k in cols])
    meta = {k: v for k, v in d.items() if k != 'rows'}
    meta['n_rows'] = len(rows)
    meta['sectors'] = sm['sectors']
    e = json.load(open(os.path.join(src, 'etf.json'), encoding='utf-8'))
    with open(os.path.join(out, 'etfs.csv'), 'w', encoding='utf-8', newline='') as f:
        w = csv.writer(f)
        w.writerow(['t', 'n', 'cat', 'ac', 'aum', 'er', 'yld', 'p', 'r1y', 'r'])
        for r in e['rows']:
            w.writerow([cell(x) for x in (str(r['t']), r.get('n'), r.get('cat'), r.get('ac'), num(r.get('aum')), num(r.get('er')),
                        num(r.get('yld')), num(r.get('p')), num(r.get('r1y')), json.dumps(r, ensure_ascii=False, separators=(',', ':')))])
    emeta = {k: v for k, v in e.items() if k != 'rows'}
    with open(os.path.join(out, 'meta.csv'), 'w', encoding='utf-8', newline='') as f:
        w = csv.writer(f)
        w.writerow(['k', 'v'])
        w.writerow(['data', json.dumps(meta, ensure_ascii=False)])
        w.writerow(['etf', json.dumps(emeta, ensure_ascii=False)])
    # load.sql이 읽는 \copy 명령(경로와 열 목록)
    ap = lambda n: os.path.abspath(os.path.join(out, n)).replace("'", "''")
    with open(os.path.join(out, 'copy.sql'), 'w', encoding='utf-8') as f:
        f.write(f"\\copy s_companies ({', '.join(cols)}) from '{ap('companies.csv')}' with (format csv, header true)\n")
        f.write(f"\\copy s_etfs (t, n, cat, ac, aum, er, yld, p, r1y, r) from '{ap('etfs.csv')}' with (format csv, header true)\n")
        f.write(f"\\copy s_meta (k, v) from '{ap('meta.csv')}' with (format csv, header true)\n")
    print(f'companies {len(rows)}, etfs {len(e["rows"])}')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
