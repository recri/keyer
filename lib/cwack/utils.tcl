package provide cwack::utils 1.0

proc read-data {file} {
    if {[catch {open $file r} fp]} { return {} }
    if {[catch {read $fp} data]} { close $fp; return {} }
    catch {close $fp}
    return $data
}
proc write-data {file data} {
    if {[catch {open $file w} fp]} { return {} }
    if {[catch {puts $fp $data}]} { close $fp; return {} }
    catch {close $fp}
    return $data
}
proc append-data {file data} {
    if {[catch {open $file a} fp]} { return {} }
    if {[catch {puts -nonewline $fp $data}]} { close $fp; return {} }
    catch {close $fp}
    return $data
}

proc expand-from-to-incr {{from 1} {to 10} {incr 1}} {
    return [list -from $from -to $to -increment $incr]
}
