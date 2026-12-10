xquery version "3.1";

module namespace dts="http://hxwd.org/lib/dts";

import module namespace cat="http://hxwd.org/lib/text-catalog" at "text-catalog.xqm";
import module namespace pass="http://hxwd.org/lib/passages" at "passages.xqm";
import module namespace config="http://hxwd.org/config" at "../config.xqm";

declare namespace tei="http://www.tei-c.org/ns/1.0";

declare variable $dts:context := "https://dtsapi.org/context/v1.0.json";
declare variable $dts:reader := "https://hxwd.org/textview.html?location=";
declare variable $dts:page-size := 100;
declare variable $dts:tei := "application/tei+xml";
declare variable $dts:taxonomy := doc($config:tls-texts-taxonomy)//tei:category[@xml:id = "kr-categories"];

declare function dts:query($url as xs:string, $params as map(*)) as xs:string {
    let $pieces :=
        for $key in sort(map:keys($params))
        for $value in $params($key)
        return encode-for-uri($key) || "=" || encode-for-uri(string($value))
    return $url || (if (exists($pieces)) then "?" || string-join($pieces, "&amp;") else "")
};

declare function dts:error($status as xs:integer, $message as xs:string) as map(*) {
    map {
        "status": $status,
        "body": map {"@context": $dts:context, "@type": "Status", "statusCode": $status, "description": $message}
    }
};

declare function dts:ok($body as item(), $link as xs:string?) as map(*) {
    map {"status": 200, "body": $body, "link": $link}
};

declare function dts:entry($base as xs:string) as map(*) {
    dts:ok(map {
        "@context": $dts:context, "dtsVersion": "1.0", "@type": "EntryPoint", "@id": $base || "/",
        "collection": $base || "/collection{?id,page,nav}",
        "navigation": $base || "/navigation{?resource,ref,start,end,down,tree,page}",
        "document": $base || "/document{?resource,ref,start,end,tree,mediaType}"
    }, ())
};

declare function dts:page($members as item()*, $page as xs:integer, $url as xs:string, $params as map(*)) as map(*) {
    let $last := max((1, xs:integer(ceiling(count($members) div $dts:page-size))))
    let $link := function($n as xs:integer) { dts:query($url, map:put($params, "page", $n)) }
    return map:merge((
        map {"member": array {subsequence($members, ($page - 1) * $dts:page-size + 1, $dts:page-size)}},
        if ($last gt 1 or map:contains($params, "page")) then
            map {"view": map {
                "@id": $link($page), "@type": "Pagination", "first": $link(1), "last": $link($last),
                "previous": if ($page gt 1) then $link(min(($last, $page - 1))) else (),
                "next": if ($page lt $last) then $link($page + 1) else ()
            }}
        else ()
    ))
};

declare function dts:positive-page($params as map(*)) as xs:integer? {
    let $page := ($params?page, "1")[1]
    return if ($page castable as xs:integer and xs:integer($page) gt 0) then xs:integer($page) else ()
};

declare function dts:categories($text as element(tei:TEI)) as xs:string+ {
    let $targets := $text/tei:teiHeader/tei:profileDesc/tei:textClass/tei:catRef[@scheme = "#kr-categories"]/@target
    let $ids := distinct-values($targets ! tokenize(normalize-space(.), "\s+")[starts-with(., "#")] ! substring(., 2))
    let $valid := $dts:taxonomy//tei:category[@xml:id = $ids]/@xml:id/string()
    return if (exists($valid)) then $valid else "uncategorized"
};

declare function dts:work-id($text as element(tei:TEI)) as xs:string {
    "https://hxwd.org/" || cat:reader-link(string($text/@xml:id))
};

declare function dts:text($id as xs:string) as element(tei:TEI)? {
    let $location := if (starts-with($id, $dts:reader)) then
                        replace(substring-after($id, $dts:reader), "&amp;prec=0$", "")
                     else $id
    return cat:get($location)
};

declare function dts:resource($base as xs:string, $text as element(tei:TEI)) as map(*) {
    let $id := dts:work-id($text)
    let $file := $text/tei:teiHeader/tei:fileDesc
    let $rights := $file/tei:publicationStmt/tei:availability/tei:licence/@target/string()
    let $authors := $file/tei:titleStmt/tei:author
    let $language := $text/tei:teiHeader/tei:profileDesc/tei:langUsage/tei:language/@ident/string()
    let $handles := cat:handles($text)
    let $metadata := map:merge((
        if ($handles) then map {"dct:alternative": array {
            for $handle in $handles return map {"value": normalize-space($handle), "lang": string(($handle/@xml:lang, "und")[1])}
        }} else (),
        if ($authors) then map {"dct:creator": array {
            for $author in $authors return map {"value": normalize-space($author), "lang": string(($author/@xml:lang, "und")[1])}
        }} else (),
        if (exists($rights)) then map {"dct:license": array {$rights}} else (),
        if (exists($language)) then map {"dct:language": array {
            for $lang in $language return map {"value": $lang, "lang": "und"}
        }} else ()
    ))
    return map:merge((
        map {
            "@id": $id, "@type": "Resource", "dtsVersion": "1.0", "title": cat:title($text),
            "totalParents": count(dts:categories($text)), "totalChildren": 0,
            "collection": dts:query($base || "/collection", map {"id": $id}) || "{&amp;page,nav}",
            "navigation": dts:query($base || "/navigation", map {"resource": $id}) || "{&amp;ref,start,end,down,tree,page}",
            "document": dts:query($base || "/document", map {"resource": $id}) || "{&amp;ref,start,end,tree,mediaType}",
            "mediaTypes": array {$dts:tei}
        },
        if (map:size($metadata)) then map {"dublinCore": $metadata} else ()
    ))
};

declare function dts:category-parent($id as xs:string) as xs:string? {
    if ($id = "hxwd") then ()
    else string(($dts:taxonomy//tei:category[@xml:id = $id]/parent::tei:category/@xml:id[. != "kr-categories"], "hxwd")[1])
};

declare function dts:category-children($id as xs:string) as xs:string* {
    if ($id = "hxwd") then ($dts:taxonomy/tei:category/@xml:id/string(), "uncategorized")
    else $dts:taxonomy//tei:category[@xml:id = $id]/tei:category/@xml:id/string()
};

declare function dts:category($base as xs:string, $id as xs:string, $members as map(*)) as map(*) {
    map {
        "@id": $id, "@type": "Collection", "dtsVersion": "1.0",
        "title": if ($id = "hxwd") then "HXWD source texts"
                 else if ($id = "uncategorized") then "Uncategorized"
                 else normalize-space(string(($dts:taxonomy//tei:category[@xml:id = $id]/tei:catDesc, $id)[1])),
        "totalParents": count(dts:category-parent($id)),
        "totalChildren": count(dts:category-children($id)) + count($members($id)),
        "collection": dts:query($base || "/collection", map {"id": $id}) || "{&amp;page,nav}"
    }
};

declare function dts:collection($base as xs:string, $params as map(*)) as map(*) {
    let $id := ($params?id, "hxwd")[1]
    let $nav := ($params?nav, "children")[1]
    let $page := dts:positive-page($params)
    let $is-category := $id = ("hxwd", "uncategorized", $dts:taxonomy//tei:category/@xml:id)
    let $text := if ($is-category) then () else dts:text($id)
    return
        if (empty($page) or not($nav = ("parents", "children"))) then dts:error(400, "Invalid collection navigation or page.")
        else if (not($is-category) and empty($text)) then dts:error(404, "Collection or resource not found.")
        else
            let $members := if ($is-category or $nav = "parents") then
                map:merge(for $t in cat:all()
                    for $category in dts:categories($t)
                    return map:entry($category, $t), map {"duplicates": "combine"})
                else map {}
            let $item := if ($is-category) then dts:category($base, $id, $members)
                         else dts:resource($base, $text)
            let $children :=
                if ($nav = "parents") then
                    for $parent in (if ($is-category) then dts:category-parent($id) else dts:categories($text))
                    return dts:category($base, $parent, $members)
                else if ($is-category) then (
                    dts:category-children($id) ! dts:category($base, ., $members),
                    (: Build metadata for this page below, after slicing. :)
                    $members($id)
                )
                else ()
            let $paged := dts:page($children, $page, $base || "/collection", $params)
            let $presented := array {
                for $member in $paged?member?*
                return if ($member instance of element(tei:TEI)) then dts:resource($base, $member) else $member
            }
            return dts:ok(map:merge(($item, map {"@context": $dts:context},
                map:put($paged, "member", $presented))), ())
};

declare function dts:citable($unit as map(*)) as map(*) {
    let $metadata := map:merge((
        if ($unit?title or $unit?number) then map {"title": array {
            map {"value": ($unit?title[. != ""], $unit?number)[1], "lang": if ($unit?title) then "zh" else "und"}
        }} else (),
        if ($unit?anchor) then map {
            "dct:relation": array {"https://hxwd.org/" || cat:reader-link($unit?anchor)}
        } else ()
    ))
    return map:merge((
        map {"@type": "CitableUnit", "identifier": $unit?identifier, "level": $unit?level,
             "parent": $unit?parent, "citeType": $unit?kind},
        if (map:size($metadata)) then map {"dublinCore": $metadata} else ()
    ))
};

declare function dts:structure($units as map(*)*, $level as xs:integer) as map(*)* {
    for $kind in distinct-values($units[?level = $level]?kind)
    let $children := dts:structure($units, $level + 1)
    return map:merge((
        map {"@type": "CiteStructure", "citeType": $kind},
        if (exists($children)) then map {"citeStructure": array {$children}} else ()
    ))
};

declare function dts:passage($base as xs:string, $params as map(*), $navigation as xs:boolean) as map(*) {
    let $range := exists(($params?start, $params?end))
    let $ref := exists($params?ref)
    let $depth := $params?down
    let $down := if ($depth castable as xs:integer) then xs:integer($depth) else ()
    let $page := dts:positive-page($params)
    let $text := if ($params?resource) then dts:text($params?resource) else ()
    return
        if (not($params?resource) or ($range and ($ref or not($params?start and $params?end))) or ($ref and not($params?ref))) then
            dts:error(400, "Provide a resource and either ref or both start and end.")
        else if ($navigation and (empty($page) or (exists($depth) and (empty($down) or $down lt -1)))) then
            dts:error(400, "Invalid navigation depth or page.")
        else if (empty($text)) then dts:error(404, "Resource not found.")
        else if (not($navigation) and exists($params?mediaType) and $params?mediaType ne $dts:tei) then
            dts:error(404, "Media type unavailable for this resource.")
        else
            let $link := dts:query($base || "/collection", map {"id": dts:work-id($text)})
            return
                if (not($navigation or $range or $ref)) then dts:ok($text, $link)
                else
                    let $units := pass:tree($text)
                    let $first := if ($range) then pass:resolve($units, $params?start)
                                  else if ($ref) then pass:resolve($units, $params?ref) else ()
                    let $last := if ($range) then pass:resolve($units, $params?end) else $first
                    return
                        if (empty($units) and $navigation) then dts:navigation($base, $params, $text, (), (), (), $down, $page)
                        else if (exists($params?tree)) then dts:error(404, "Citation tree not found.")
                        else if ($navigation and ($down = 0 and not($ref) or empty($down) and not($ref or $range))) then
                            dts:error(400, "Provide ref, a range, or a nonzero navigation depth.")
                        else if (($range or $ref) and (count($first) ne 1 or count($last) ne 1 or
                            (count($first) = 1 and count($last) = 1 and $first?node >> $last?node))) then
                            dts:error(404, "Passage reference or range not found.")
                        else if ($navigation) then dts:navigation($base, $params, $text, $units, $first, $last, $down, $page)
                        else dts:ok(pass:fragment($text, $first, $last), $link)
};

declare function dts:navigation($base as xs:string, $params as map(*), $text as element(tei:TEI),
    $units as map(*)*, $first as map(*)?, $last as map(*)?, $down as xs:integer?, $page as xs:integer) as map(*) {
    let $range := exists($params?start)
    let $url := $base || "/navigation"
    let $include := exists($down) or empty($units)
    let $depth := if ($down = -1) then max(($units?level, 0))
                  else max(($first?level, $last?level, 0)) + $down
    let $members :=
        if (not($include)) then ()
        else if ($down = 0) then
            $units[deep-equal(.?parent, $first?parent)]
        else if (exists($first)) then
            let $end := pass:last($last)
            return
                for $unit in $units[?level le $depth]
                let $node := $unit?node
                where $node is $first?node or ($node >> $first?node and not($node >> $end))
                return $unit
        else $units[?level le $depth]
    let $page-data := if ($include) then dts:page($members, $page, $url, $params) else map {}
    return dts:ok(map:merge((
        map {
            "@context": $dts:context, "@id": dts:query($url, $params), "@type": "Navigation", "dtsVersion": "1.0",
            "resource": map:put(dts:resource($base, $text), "citationTrees",
                array {if (exists($units)) then map {"@type": "CitationTree", "citeStructure": array {dts:structure($units, 1)}} else ()})
        },
        if ($range and exists($first)) then map {"start": dts:citable($first), "end": dts:citable($last)}
        else if (exists($first)) then map {"ref": dts:citable($first)} else (),
        if ($include) then map:put($page-data, "member", array {$page-data?member?* ! dts:citable(.)}) else ()
    )), ())
};
