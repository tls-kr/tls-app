xquery version "3.1";

import module namespace config="http://hxwd.org/config" at "/db/apps/tls-app/modules/config.xqm";
import module namespace tlslib="http://hxwd.org/lib" at "/db/apps/tls-app/modules/tlslib.xql";
import module namespace ltr="http://hxwd.org/lib/translation" at "/db/apps/tls-app/modules/lib/translation.xqm";
import module namespace lu="http://hxwd.org/lib/utils" at "/db/apps/tls-app/modules/lib/utils.xqm";
import module namespace sgn="http://hxwd.org/signup" at "/db/apps/tls-app/modules/signup.xql";

declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";

sgn:check-approved()