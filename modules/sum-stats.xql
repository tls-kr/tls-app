xquery version "3.1";
(:~
: This module provides functions that calculate and process statistics about the content of tls-data
: they are intended to be called eg. from the scheduler.

: @author Christian Wittern  cwittern@yahoo.com
: @version 1.0
:)


import module namespace config="http://hxwd.org/config" at "config.xqm";
import module namespace tlslib="http://hxwd.org/lib" at "tlslib.xql";
import module namespace ltr="http://hxwd.org/lib/translation" at "lib/translation.xqm";
import module namespace lu="http://hxwd.org/lib/utils" at "lib/utils.xqm";
import module namespace sgn="http://hxwd.org/signup" at "signup.xql";

declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";

declare function local:tr($tr){
    let $type := lower-case(head($tr/td)) => replace(' ', '-')
    where ($type)
    return 
        map:merge(
        for $t at $pos in tail($tr/td)
        return
        map:entry($type||'-'||$pos, $t/text())
        )
};

subsequence(
for $e in collection('/db/apps/tls-data/statistics')//div[@type='statistics']
let $date := format-dateTime(xs:dateTime($e/@modified), '[Y0001]-[M01]-[D01]')
, $m := substring($date, 1, 7)
group by $m
order by $m ascending
return 
map:entry($date[1], 
  for $tr in $e[1]/table[@id="stat-overview"]//tr
  return local:tr($tr)) 
,1, 10)