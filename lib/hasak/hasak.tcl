package provide hasak::hasak 1.0

package require sdrtcl::midi

array set data {
    device hasak-tcl
    interval 50
    handler {}
}

proc timeout {} {
    foreach event [$::data(device) get] {
	foreach {frame midi} $event break
	binary scan $midi c* bytes
	set out [format {%8lu} $frame]
	foreach b $bytes {
	    append out [format { %02x} [expr {$b&0xff}]]
	}
	puts $out
    }	
    set ::data(handler) [after $::data(interval) timeout]
}

proc hasak argv {
    puts "hasak $argv"
    sdrtcl::midi $::data(device)
    $::data(device) activate
    $::data(device) start
    timeout
}
