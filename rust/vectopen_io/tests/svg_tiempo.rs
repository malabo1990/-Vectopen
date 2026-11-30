// Tiempo de lectura de un SVG grande (SVG_BENCH=ruta). cargo test --release --test svg_tiempo -- --nocapture --ignored
#[test]
#[ignore]
fn tiempo_svg() {
    let p = std::env::var("SVG_BENCH").expect("SVG_BENCH");
    let t0 = std::time::Instant::now();
    let bytes = std::fs::read(&p).unwrap();
    let t1 = t0.elapsed();
    let doc = vectopen_io::svg::parse(&bytes).unwrap();
    let t2 = t0.elapsed();
    println!("leer {:?}  usvg+modelo {:?}  elementos {}", t1, t2 - t1, doc.items.len());
}

#[test]
#[ignore]
fn tiempo_lotes() {
    let p = std::env::var("SVG_BENCH").expect("SVG_BENCH");
    let t0 = std::time::Instant::now();
    let bytes = std::fs::read(&p).unwrap();
    let doc = vectopen_io::svg::parse(&bytes).unwrap();
    let t1 = t0.elapsed();
    let segs = vectopen_io::bulk::segments(doc.items, 0.07, 256, 512);
    let t2 = t0.elapsed();
    let mut tiles = 0; let mut verts = 0; let mut idx = 0; let mut items = 0; let mut json = 0;
    for s in &segs {
        match s {
            vectopen_io::bulk::Segment::Bulk(ts) => for t in ts { tiles += 1; verts += t.verts.len(); idx += t.idx.len(); json += t.json.len(); },
            vectopen_io::bulk::Segment::Items(v) => items += v.len(),
        }
    }
    println!("svg {:?}  lotes {:?}  bloques {} sueltos {} vértices {} índices {} json {} MB", t1, t2 - t1, tiles, items, verts, idx, json >> 20);
}

#[test]
#[ignore]
fn rapida_igual_que_usvg() {
    use vectopen_io::model::Item;
    let p = std::env::var("SVG_CMP").expect("SVG_CMP");
    let bytes = std::fs::read(&p).unwrap();
    let a = vectopen_io::fast_svg::try_parse(&bytes).expect("vía rápida");
    let b = vectopen_io::svg::parse_usvg(&bytes).unwrap();
    assert_eq!(a.items.len(), b.items.len());
    assert_eq!(a.size, b.size);
    let mut maxd = 0f32; let mut colors = 0; let mut widths = 0;
    for (x, y) in a.items.iter().zip(b.items.iter()) {
        if let (Item::Path(x), Item::Path(y)) = (x, y) {
            let bb = |it: &vectopen_io::model::PathItem| { let mut r=[f32::MAX,f32::MAX,f32::MIN,f32::MIN]; for s in &it.subs { for q in &s.anchors { r=[r[0].min(q[0]),r[1].min(q[1]),r[2].max(q[0]),r[3].max(q[1])]; } } r };
            let (r1, r2) = (bb(x), bb(y));
            for k in 0..4 { maxd = maxd.max((r1[k]-r2[k]).abs()); }
            if x.fill != y.fill || x.stroke != y.stroke { colors += 1; }
            if (x.width - y.width).abs() > 1e-3 { widths += 1; }
        }
    }
    println!("figuras {}  máx. diferencia de caja {:.4} px  colores distintos {}  grosores distintos {}", a.items.len(), maxd, colors, widths);
    assert!(maxd < 0.05 && colors == 0 && widths == 0);
}
