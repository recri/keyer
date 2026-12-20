#
# Copyright (C) 2020 by Roger E Critchlow Jr, Charlestown, MA, USA.
# Copyright (C) 2026 by Roger E Critchlow Jr, Las Cruces, NM, USA.
# 
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 3 of the License, or
# (at your option) any later version.
# 
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# 
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307 USA
# 
package provide cwack::cwack 1.0.0

package require Tk
package require snit

package require morse::morse
package require morse::dicts

namespace eval sdrtk {} 
package require sdrtk::dialbook
package require sdrtk::cw-decode-view
package require sdrtk::llabel
package require sdrtk::lspinbox

namespace eval cwack {}
package require cwack::utils
package require cwack::mathfunc
package require cwack::progressbar
package require cwack::lradiobutton
package require cwack::lscale

package require cwack::word-file-names

#
# generate morse code to be echoed back
#
# echo via key or paddle connected to a practisc oscillator
# and decoded from audio side
#

snit::widget cwack::cwack {

    # this is all the keyer wiring for multiple response inputs
    # mostly invisible to the rest of the program

    option -chk -default {};	# challenge keyer
    option -cho -default {};	# challenge keyer oscillator
    option -dto1 -default {};	# challenge detone
    option -dto2 -default {};	# response detone
    option -dti1 -default {};	# challenge detimer
    option -dti2 -default {};	# response detimer
    option -dec1 -default {};	# challenge decoder
    option -dec2 -default {};	# response decoder
    option -out -default {};	# output mixer
    option -dict -default itu;  # morse dictionary, not really itu, augmented
    option -font -default TkDefaultFont
    option -foreground -default black -configuremethod ConfigText
    option -background -default white -configuremethod ConfigText
    
    # challenge keyer options
    
    # speed of challenge keyer
    option -prompt-wpm -default 20
    option -prompt-wpm-label -default {WPM}
    option -prompt-wpm-tooltip -default {Words per minute used for prompt keyer}
    option -prompt-wpm-values -default {15 50 0.5}
    
    # tone of challenge keyer
    option -prompt-tone -default 600
    option -prompt-tone-label -default {Hz}
    option -prompt-tone-tooltip -default {Tone used for prompt keyer}
    option -prompt-tone-values -default {300 900}
    
    # output gain of challenge keyer
    option -prompt-gain -default 0
    option -prompt-gain-label -default {Volume}
    option -prompt-gain-tooltip -default {Output gain in decibels for prompt keyer}
    option -prompt-gain-values -default {-30 6}
    
    # other details of challenge keyer might be exposed
    
    # game play options

    # initial dits length difficutly
    option -initial-dits -default 1
    option -initial-dits-label -default {Dits}
    option -initial-dits-tooltip -default {Initial value of dit length for prompts}
    option -initial-dits-values -default {1 50}

    # size of pool of prompts to be cleared
    option -pool-size -default 25
    option -pool-size-label -default Pool
    option -pool-size-values -default {5 100}
    
    # number of consecutive right answers to clear a prompt
    option -bar-height -default 1
    option -bar-height-label -default Bar
    option -bar-height-values -default {1 1000 1}

    # source of prompts
    option -word-list -default overlearn3
    option -word-list-label -default Words
    option -word-list-values -default {overlearn3}
    
    # length of session in minutes
    option -session-minutes -default 1
    option -session-minutes-label -default {Minutes}
    option -session-minutes-tooltip -default {Session length in minutes}
    option -session-minutes-values -default {1 120}
    
    # new options
    option -wrong-color -default "#D81B60"
    option -right-color -default "#1E88E5"
    option -pass-color -default "#777"
    option -neutral-color -default "#111"
    option -min-ms-to-respond -default 3000
    
    # configuration variables
    variable conf -array {
	config-options {
	    -dict -initial-dits -pool-size -word-list -bar-height -session-minutes -prompt-wpm -prompt-tone -prompt-gain
	}
    }

    variable data -array {
	handler {}
	challenge {}
	challenge-trimmed {}
	response {}
	response-trimmed {}
	state {}

	word-list {}
	word-list-index 0
	prompt-right {}
	prompt-wrong {}
	prompt-wrong-unique {}
	prompt-pass {}
	prompt-promoted {}
	prompt-total {}
	dits-min 1
	dits-max 1
    }

    constructor {args} {
	set options(-word-list-values) [word-file-names]
	$self configurelist $args
	bind $win <ButtonPress-3> [mymethod option-menu %X %Y]
	bind all <KeyPress> [mymethod keypress %A]
	bind $win <Destroy> [list destroy .]
	# five tabs in a notebook
	pack [ttk::notebook $win.echo] -fill both -expand true
	$win.echo add [$self play-tab $win.play] -text Play
	$win.echo add [$self about-tab $win.about] -text About
	$win.echo add [$self sandbox-tab $win.sandbox] -text Sandbox
	$win.echo add [$self option-tab $win.dial] -text Options
	bind $win.echo <<NotebookTabChanged>> [mymethod swaptabs]
	after 500 [mymethod setup]
    }
    
    method swaptabs {} {
	switch -glob [$win.echo select] {
	    *play {
		# steal back the detimer on keyboard and key
		if {[$options(-dec2) cget -detime] eq {}} {
		    $options(-dec2) configure -detime [$win.sandbox cget -detime]
		    $win.sandbox configure -detime {}
		}
	    }
	    *sandbox {
		# steal the detimer on keyboard and key
		# $win.play configure -detime {}
		if {[$win.sandbox cget -detime] eq {}} {
		    $win.sandbox configure -detime [$options(-dec2) cget -detime]
		    $options(-dec2) configure -detime {}
		}
	    }
	    *about {
	    }
	    *dial -
	    *option {
	    }
	    default {
		error "uncaught NotebookTabChanged select [$win.echo select]"
	    }
	}
    }

    method keypress {a} { 
    }

    proc trace-puts {msg} { puts $msg }
    
    #
    # configuration and history
    #
    method initialize-cwack-config {} { 
	if { ! [file exists ~/.config/cwack/config.tcl]} {
	    if { ! [file exists ~/.config/cwack]} {
		if { ! [file exists ~/.config]} {
		    file mkdir ~/.config
		}
		file mkdir ~/.config/cwack
	    }
	    write-data ~/.config/cwack/config.tcl {}
	    write-data ~/.config/cwack/history.tcl {}
	}
    }
    method load-cwack-config {} { array set options [string trim [read-data ~/.config/cwack/config.tcl]] }
    method save-cwack-config {} { write-data ~/.config/cwack/config.tcl [concat {*}[lmap opt $conf(config-options) {list $opt $options($opt)}]] }
    method append-cwack-history {session} { 
	append-data ~/.config/cwack/history.tcl "$session"
    }
    method clear-cwack-config {} { exec cat /dev/null > ~/.config/cwack/cwack.tcl }
    method clear-cwack-history {} { exec cat /dev/null > ~/.config/cwack/history.tcl }
    proc when-not-busy {args} {
	set cmd [lindex $args 0]
	while {[$cmd is-busy]} { after 10 }
	if {[catch {{*}$args} message]} {
	    error {$message} running {$args}"
	}
    }

    method setup {} {
	expr {srand([clock millis])}; # FIX.ME figure out a better place for this
	$self initialize-cwack-config
	$self load-cwack-config
	foreach opt $conf(config-options) { $self update $opt $options($opt) }
	$win.echo select $win.play
	$win.play.text tag configure wrong -foreground $options(-wrong-color)  -justify center
	$win.play.text tag configure right -foreground $options(-right-color) -justify center
	$win.play.text tag configure pass  -foreground $options(-pass-color) -justify center
	$win.play.text tag configure reddish -foreground $options(-wrong-color)
	$win.play.text tag configure bluish -foreground $options(-right-color)
	$win.play.text tag configure black  -foreground $options(-neutral-color)
	$win.play.text tag configure gray  -foreground $options(-pass-color)
	when-not-busy $options(-chk) configure -dict $options(-dict)
	$options(-dec1) configure -dict $options(-dict)
	$options(-dec2) configure -dict $options(-dict)
	set data(state) start
	after 1 [mymethod test]
    }
    
    proc morse-escape-prosign {str} {
	set escaped {}
	foreach c [morse-word-split $str] {
	    if {[regexp {^<(.+)>$} $c all meat]} {
		switch [string length $meat] {
		    2 { append escaped \\$meat }
		    3 { append escaped \\\\$meat }
		    default { error "excessively long prosign $c" }
		}
	    } else {
		append escaped $c
	    }
	}
	return $escaped
    }

    proc morse-dit-length {dict p} {
	set len [expr {(1+[morse-word-length [$dict] $p])/2}]
	# trace-puts "morse-dit-length $dict $p -> $len"
	return $len
    }

    #
    # state machine
    method timeout {} {
	while {1} {
	    # check if explicitly paused
	    if { ! $data(play/pause)} {
		$self status-line "Press Play to continue."
		return
	    }
	    # compute time elapsed
	    set data(play-time) [accumulate-playtime {*}$data(session-stamps) play [clock millis]]
	    set data(session-time) [format-time $data(play-time)]
	    # update challenge text
	    append data(challenge) [$options(-dec1) get]
	    # trimmed challenge
	    set data(trimmed-challenge) [string trim $data(challenge)]
	    set data(n-t-c) [string length $data(trimmed-challenge)]
	    # update response text
	    append data(response) [$options(-dec2) get]
	    # trimmed response, collapse multiple spaces to single space
	    set data(trimmed-response) [string trim [regsub -all {  +} $data(response) { }]]
	    set data(n-t-r) [string length $data(trimmed-response)]
	    # this says that the trimmed response has at least one character, 
	    # and the last character in the untrimmed response is a space
	    set data(response-space) [expr {$data(n-t-r) > 0 && [regexp {^.* $}  $data(response)]}]
	    # switch on state
	    # puts "$data(state)"
	    $self status-line $data(state)
	    switch $data(state) {
		start {
		    ## initialize data
		    ## get selected word set
		    ## choose initial prompt set
		    ## initialize scores
		    array set data [list \
					session-time 0 \
					session-time-limit [expr {int($options(-session-minutes)*60*1000)}] \
					session-stamps [list play [clock millis]] \
					response-time 0 \
					challenge {} \
					trimmed-challenge {} \
					response {} \
					trimmed-response {} \
					time-wait [clock millis] \
					time-challenge 0 \
					time-of-echo 0 \
					time-to-echo 0 \
					state wait-before-new-challenge \
					prompt-promoted {}  prompt-total {} \
					prompt-right {} prompt-wrong {} prompt-wrong-unique {} prompt-pass {} \
					init-index 0 end-index 0 \
					pct-right 0 \
					completed 0
				   ]
		    $self prompt-make
		    # $self score-current
		    if {[$self prompt-set] eq {}} { error "no sample to play from" }
		}
		wait-before-new-challenge {
		    if {$data(play-time) >= $data(session-time-limit)} {
			$self status-line "Session complete"
			$self play-button play/pause
			set data(state) start
			$self score-session
			continue
		    }
		    # should this timeout be a word space?
		    if {[clock millis]-$data(time-wait) > 250} {
			set data(state) new-challenge
		    }
		}
		new-challenge {
		    # draw a new prompt from the prompt set
		    array set data [list challenge {} trimmed-challenge {} response {} trimmed-response {} state challenge ]
		    set data(pre-challenge-index) [$self sample-draw-index]
		    set data(pre-challenge-name) [$self word-name $data(pre-challenge-index)]
		    # number of characters in the prechallenge name
		    set data(n-p-c) [string length $data(pre-challenge-name)]
		    # dit length
		    set data(challenge-dits) [morse-dit-length $options(-dict) $data(pre-challenge-name)]
		    # ms per dit in challenge wpm
		    set data(challenge-dit-ms) [morse-dit-ms $options(-prompt-wpm)]
		    # ms per dit in response wpm
		    set data(response-dit-ms) [morse-dit-ms $options(-prompt-wpm)]
		    # ms for response
		    set data(challenge-response-ms) [expr {$data(challenge-dits)*($data(challenge-dit-ms)+$data(response-dit-ms))}]
		}
		wait-before-reissue-challenge {
		    # or before initial challenge
		    # maybe end of session
		    if {$data(play-time) >= $data(session-time-limit)} {
			# $self status-line "Session complete"
			$self play-button play/pause
			set data(state) start
			$self score-session
			continue
		    }
		    # should this timeout be a word space?
		    if {[clock millis]-$data(time-wait) > 250} {
			array set data [list challenge {} trimmed-challenge {} response {} trimmed-response {} state challenge ]
		    }
		}
		challenge {
		    array set data [list challenge {} trimmed-challenge {} response {} trimmed-response {} ]
		    if {$options(-chk) ne {}} {
			if {[$options(-chk) is-busy]} {
			    puts "not issuing challenge [string toupper $data(pre-challenge-name)] because keyer is-busy"
			} else {
			    array set data [list time-challenge [clock millis] state wait-challenge-echo]
			    $options(-chk) puts [morse-escape-prosign [string toupper $data(pre-challenge-name)]]
			    # puts "challenge {$data(pre-challenge-name)}"
			}
		    }
		}
		wait-challenge-echo {
		    $self status-line "Waiting for challenge to echo $data(pre-challenge-name)."
		    # if {[string match <*> $data(pre-challenge-name)]} { puts "$data(pre-challenge-name) received $data(challenge) $data(trimmed-challenge)" }
		    if {$data(n-p-c) > $data(n-t-c)} {
			# waiting for more input
			break
		    }
		    if {[string first $data(pre-challenge-name) $data(trimmed-challenge)] >= 0} {
			# $self status-line ""
			set t [clock millis]
			# okay, the time-to-echo is 8 times the time it took to send the challenge
			# but that gets to be too short for E at higher speeds
			set data(time-of-echo) $t
			set data(time-to-echo) [expr {max(8*($t-$data(time-challenge)), $options(-min-ms-to-respond))}]
			set data(state) wait-response-echo
			# puts "time-to-echo $data(time-to-echo) for $data(pre-challenge-name)"
			continue
		    } 
		    if {$data(n-t-c) != 0} {
			# $self status-line ""
			# puts "wait-challenge-echo {$data(pre-challenge)} and {$data(challenge)}"
			array set data [list time-wait [clock millis] state wait-before-new-challenge]
			continue
		    }
		    break
		}
		wait-response-echo {
		    # this is using space to terminate the response, which won't work for phrases with spaces.
		    # $self status-line "Waiting for response ... {$data(trimmed-challenge)} {$data(trimmed-response)}"
		    set data(response-time) [format %.0f [expr {[clock millis]-$data(time-challenge)}]]
		    if {$data(response-space)} {
			# this is the clause that recognizes success
			if {[string equal $data(trimmed-challenge) $data(trimmed-response)]} {
			    lappend data(prompt-total) $data(trimmed-challenge)
			    lappend data(prompt-right) $data(trimmed-challenge)
			    $self status "\n" normal $data(trimmed-challenge) right
			    # trace-puts "right $data(trimmed-challenge) index $data(pre-challenge-index) bar $data(prompts)"
			    # $self score-current
			    array set data [list time-wait [clock millis] state wait-before-new-challenge]
			    # count the success
			    dict incr data(prompts) $data(pre-challenge-index)
			    if {[dict get $data(prompts) $data(pre-challenge-index)] >= $options(-bar-height)} {
				lappend data(prompt-promoted) $data(trimmed-challenge)
				# trace-puts "count post incr [dict get $data(prompts) $data(pre-challenge-index)] and bar height $options(-bar-height)"
				$self sample-replace-index $data(pre-challenge-index)
				# trace-puts "replace $data(pre-challenge-index) -> [$self prompt-set]"
			    }
			    break
			}
			# this is the clause that recognizes failure
			if {$data(n-t-r) > 0 && [string first $data(trimmed-response) $data(trimmed-challenge)] < 0} {
			    lappend data(prompt-total) $data(trimmed-challenge)
			    lappend data(prompt-wrong) $data(trimmed-challenge)
			    if {$data(trimmed-challenge) ni $data(prompt-wrong-unique)} {
				lappend data(prompt-wrong-unique) $data(trimmed-challenge)

			    }
			    $self status "\n" normal "$data(trimmed-challenge)" wrong
			    # score, clear the count of consecutive correct answers
			    dict set data(prompts) $data(pre-challenge-index) 0
			    # trace-puts "wrong $data(trimmed-challenge) index $data(pre-challenge-index) bar $data(prompts)"
			    array set data [list time-wait [clock millis] state wait-before-new-challenge]
			    break
			}
		    }
		    # this is the clase that recognizes failure to respond
		    if {[clock millis] > $data(time-of-echo)+$data(time-to-echo)} {
			lappend data(prompt-total) $data(trimmed-challenge)
			lappend data(prompt-pass) $data(trimmed-challenge)
			lappend data(prompt-wrong) $data(trimmed-challenge)
			if {$data(trimmed-challenge) ni $data(prompt-wrong-unique)} {
			    lappend data(prompt-wrong-unique) $data(trimmed-challenge)
			}
			# $self score-challenge; # pass
			# $self score-current
			# score, clear the count of consecutive correct answers
			dict set data(prompts) $data(pre-challenge-index) 0
			$self status "\n" normal "$data(trimmed-challenge)" pass
			# trace-puts "pass $data(trimmed-challenge) index $data(pre-challenge-index) bar $data(prompts)"
			array set data [list time-wait [clock millis] state wait-before-new-challenge]
			continue
		    }
		    # and we reach here if we're still waiting
		}
		default { error "uncaught state $data(state)" }
	    }
	    break
	}
	$self sample-update-counts
	set data(handler) [after 10 [mymethod timeout]]
    }

    # this method displays the results of each challenge as a scrolling list
    method status {args} {
	$win.play.text insert end {*}$args
	$win.play.text see end
    }
    method status-line {arg} {
	$win.play.status-line configure -text $arg
    }

    #
    # maintain the count of play time and pause time for the current session in milliseconds
    # also maintain the start time and end time in seconds from unix epoch
    #
    proc format-time {millis} {
	# return [format {%d:%02d:%03d} [expr {($millis/1000)/60}] [expr {($millis/1000)%60}] [expr {$millis%1000}]]
	return [format {%d:%02d} [expr {($millis/1000)/60}] [expr {($millis/1000)%60}]]
    }
    proc accumulate-playtime {args} {
	#puts "accumulate-playtime $args"
	set playtime 0
	set pausetime 0
	foreach {tag millis} $args {
	    if {[info exists lasttag]} {
		switch [list $lasttag $tag] {
		    {play play} -
		    {play pause} { incr playtime [expr {$millis-$lastmillis}] }
		    {pause pause} -
		    {pause play} { incr pausetime [expr {$millis-$lastmillis}] }
		    default { error "uncaught time interval {$lasttag $tag}" }
		}
	    }
	    set lasttag $tag
	    set lastmillis $millis
	}
	return $playtime
    }
    
    method score-session {} {
	$self append-cwack-history "[list \
					$options(-prompt-wpm) wpm \
					$options(-initial-dits) dits \
					$options(-pool-size) pool \
					$options(-bar-height) bar \
					$options(-word-list) words \
					$data(session-time) min \
					$data(repeated) repeated \
					$data(repeated-unique) unique-rep \
					$data(completed) completed \
					[clock format [clock seconds] -format %Y-%m-%d-%H:%M]]\n\
					$data(prompt-wrong-unique)\n"
    }

    proc list-choose-i {n} { return [expr {int(rand()*$n)}] }
    proc list-choose {x} { return [lindex $x [list-choose-i [llength $x]]] }
    proc list-shuffle {x} {
	set y {}
	while {[llength $x]} {
	    lappend y [lindex $x [set i [list-choose-i [llength $x]]]]
	    set x [lreplace $x $i $i]
	}
	return $y
    }
    
    method word-load {} {
	# trace-puts "word-load $options(-word-list)"
	# load the word list
	package require cwack::words-$options(-word-list)
	# set the current word list
	set data(word-list) [words-$options(-word-list)]
	# compute the dits for each prompt
	set data(word-dits) [dict create]
	set last-word-dits 0
	set data(max-word-index) [llength $data(word-list)]
	for {set i 0} {$i < $data(max-word-index)} {incr i} {
	    set w [$self word-name $i]
	    $self set-word-dits $i [morse-dit-length $options(-dict) $w]
	    # puts "$i: $w: [$self word-dits $i]"
	    if {[$self word-dits $i] < ${last-word-dits}} {
		error "word=list not in dit length sorted order at $i: $w"
	    }
	}

	# find word-dits-min and word-dits-max
	set data(word-dits-min) [$self word-dits 0]
	set data(word-dits-max) [$self word-dits [expr {[llength $data(word-list)]-1}]]

	# foreach group of prompts with the same dit length, shuffle them
	catch {unset i0 i1}
	for {set i 0} {$i < [llength $data(word-list)]} {incr i} {
	    if { ! [info exists i0]} {
		set i0 $i
		set i1 $i
		set dits0 [$self word-dits $i0]
	    } elseif {[$self word-dits $i] == $dits0} {
		set i1 $i
	    } else {
		# shuffle the sub list
		if {$i0 < $i1} {
		    set data(word-list) [lreplace $data(word-list) $i0 $i1 {*}[list-shuffle [lrange $data(word-list) $i0 $i1]]]
		}
		set i0 $i
		set i1 $i
		set dits0 [$self word-dits $i0]
	    }
	}
    }

    # perform a binary search for the specified dits in the current word list
    method sample-index-for-dits {dits} {
	set n [llength $data(word-list)]
	# trace-puts "sample-index-for-dits $dits, min $data(word-dits-min) max $data(word-dits-max) n $n"
	if {$dits <= $data(word-dits-min)} { 
	    return 0 
	}
	if {$dits >= $data(word-dits-max) || $dits eq {end}} {
	    return [expr $n-5*$options(-pool-size)] 
	}
	for {set i 0} {$i < $n} {incr i} {
	    if {[$self word-dits $i] < $dits} continue
	    # trace-puts "$i [$self word-dits $i] $dits"
	    return $i
	}
	error "sample-index-for-dits $dits not found"
    }
    
    # sample make called at start
    # makes the initial working collection of prompts
    # the working collections are all integer indexes into the overall collection
    method prompt-make {} {
	# start the word list index at the specified difficulty level
	set data(word-list-index) [$self sample-index-for-dits $options(-initial-dits)]
	set data(init-index) $data(word-list-index)

	# build the current prompt set
	set data(prompts) [dict create]
	for {set i $options(-pool-size)} {$i > 0} {incr i -1} {
	    dict set data(prompts) $data(word-list-index) 0
	    incr data(word-list-index)
	}
	
	# compute the range of dits of the prompt pool
	$self prompt-dits-range

	# update the end-index and derived values
	$self sample-update-counts
    }
    
    method prompt-set {} { return [dict keys $data(prompts)] }
    
    method prompt-dits-range {} {
	set min 100000
	set max 0
	foreach i [$self prompt-set] {
	    set dits [$self word-dits $i]
	    if {$dits < $min} { set min $dits }
	    if {$dits > $max} { set max $dits }
	}
	set data(dits-min) $min
	set data(dits-max) $max
    }
    
    method n-prompt-promoted {} { llength $data(prompt-promoted) }

    method n-prompt-right {} { llength $data(prompt-right) }

    method n-prompt-wrong {} { llength $data(prompt-wrong) }

    method n-prompt-wrong-unique {} { llength $data(prompt-wrong-unique) }

    method n-prompt-total {} { llength $data(prompt-total) }
    
    method sample-draw-index {} { return [list-choose [$self prompt-set]] }
    
    method sample-update-counts {} {
	set data(session) 0
	set data(end-index) $data(word-list-index)
	set data(completed) [$self n-prompt-right]
	set data(repeated) [$self n-prompt-wrong]
	set data(repeated-unique) [$self n-prompt-wrong-unique]
    }

    # FIX.ME - this blows up in the pool size is larger than the word-list size
    method sample-replace-index {i} {
	if { ! [dict exists $data(prompts) $i]} {
	    error "sample-replace-index $i there is no such index in prompt set"
	}
	dict unset data(prompts) $i
	dict set data(prompts) [expr {$data(word-list-index)%$data(max-word-index)}] 0
	incr data(word-list-index)
	$self prompt-dits-range
	$self sample-update-counts
    }
	
    method word-name {i} { return [lindex $data(word-list) $i] }
    
    method word-dits {i} { return [dict get $data(word-dits) $i] }

    method set-word-dits {i dits} { dict set data(word-dits) $i $dits }
    
    #
    # play-tab
    #
    method play-tab {w} {
	array set data [list \
			    session-stamps {} \
			    play/pause 0 \
			    session-time [format-time 0] \
			    response-time 0 \
			    session-time-limit 100 \
			    dits-min 1 \
			    dits-max 1 \
			    init-index 0 \
			    end-index 0 \
			    ]

	$self sample-update-counts

	# the frame
	pack [ttk::frame $w] -expand true -fill both
	pack [text $w.text -height 4 -width 16 -background lightgrey -font {Courier 40 bold}] \
	    -side top -expand true -fill both
	pack [ttk::button $w.play -text Play -command [mymethod play-button play/pause]] -side top
	pack [ttk::label $w.status-line -justify center] -side top -fill x -expand true

	pack [ttk::labelframe $w.score-line] -side top -fill x -expand true
	sdrtk::llabel $w.score-line.session-time -label Elapsed -textvariable [myvar data(session-time)] -width 6
	sdrtk::llabel $w.score-line.repeated -label Repeated -textvariable [myvar data(repeated)] -width 4
	sdrtk::llabel $w.score-line.repeated-unique -label Unique -textvariable [myvar data(repeated-unique)] -width 4
	sdrtk::llabel $w.score-line.completed -label Completed -textvariable [myvar data(completed)] -width 4
	sdrtk::llabel $w.score-line.dits-min -label {Min Dits} -textvariable [myvar data(dits-min)] -width 4
	sdrtk::llabel $w.score-line.dits-max -label {Dits Max} -textvariable [myvar data(dits-max)] -width 4
	
	$w.score-line.repeated configure -foreground $options(-wrong-color)
	$w.score-line.repeated-unique configure -foreground $options(-wrong-color)
	$w.score-line.completed configure  -foreground $options(-right-color)

	foreach win {session-time repeated repeated-unique completed dits-min dits-max} {
	    $w.score-line.$win configure -font {Courier 32 bold} -anchor e -justify right -labelanchor n
	    pack $w.score-line.$win -side left -fill x -expand true
	}

	pack [ttk::frame $w.hbar0 -height 16 -borderwidth 2 -relief sunken ] -side top -fill x -expand true

	# prompt-wpm prompt-tone prompt-gain initial-dits pool-size bar-height word-list session-minutes
	pack [ttk::frame $w.grp0 ] -side top -fill x -expand true
	foreach name {prompt-wpm prompt-tone prompt-gain initial-dits pool-size bar-height word-list session-minutes} {
	    pack [sdrtk::lspinbox $w.$name] -in $w.grp0 -side left
	    $w.$name configure -label $options(-$name-label)
	    switch -exact $name {
		word-list { $w.$name configure -values $options(-word-list-values) }
		default { $w.$name configure {*}[expand-from-to-incr {*}$options(-$name-values)] }
	    }
	    $w.$name configure -textvariable [myvar options(-$name)] \
		-command [mymethod update -$name] \
		-font {* 20 bold} \
		-width 4 \
		-justify right \
		-labelanchor n
	}
	$w.word-list configure -width 10
	ttk::style configure TSpinbox -arrowsize 40
	
	return $w
    }
    method play-button {but} {
	# puts "play-button $but"
	switch $but {
	    play/pause {
		set data(play/pause) [expr {1^$data(play/pause)}]
		if {$data(play/pause)} {
		    $win.play.play configure -text Pause
		    lappend data(session-stamps) play [clock millis]
		    $self timeout
		} else {
		    $win.play.play configure -text Play
		    lappend data(session-stamps) pause [clock millis]
		    array set data [list time-pause [clock millis] state wait-before-new-challenge]
		    set data(handler) [after 10 [mymethod timeout]]
		}
	    }
	    settings {
	    }
	    default { error "uncaught button $but" }
	}
    }
    method play-text {w text score} {
	
    }
    
    #
    # sandbox-tab
    #
    method sandbox-tab {w} {
	# $options(-dti2)
	pack [sdrtk::cw-decode-view $w] -fill both -expand true
	return $w
    }
    #
    # option-tab
    #
    method option-tab {w} {
	::sdrtk::dialbook $w
	foreach text [lsort [::options get-opts]] {
	    if {[::options is-hide $text]} continue
	    
	    set type [::options get $text type]
	    set name [::options get $text name]
	    set readout [::options get $text readout]
	    
	    set wx $w.x$text
	    package require sdrtk::readout-$type
	    sdrtk::readout-$type $wx -dialbook $w \
		-text $text -info [::options get $text info] {*}$readout \
		-value [::options cget $text] -variable [::options cvar $text] -command [list ::options configure $text]
	    $w add $wx $name $type -text $text
	}
	
	if {[$w select] eq {}} { $w select 0 }
	
	return $w
    }
    #
    # about-tab
    #
    method about-tab {w} {
	ttk::frame $w
	pack [text $w.text -width 40 -background lightgrey -wrap word] -fill both -expand true
	$w.text insert end "" bold "Welcome to cwack\n" \
	    normal "cwack is a CW/Morse code trainer for your ear and your fist. " \
	    normal "Click" italic {[Play]} normal " on the " italic "Play" normal "tab and the computer will play morse code for you." \
	    normal "Echo the code back and Echo will collect statistics on your speed and accuracy."
	return $w
    }
    method update {opt {val {**NOT-PROVIDED**}}} {
	if {$val eq {**NOT-PROVIDED**}} {
	    set val $options($opt)
	}
	# puts "update $opt $val"
	set options($opt) $val
	switch -- $opt {
	    -session-minutes {}
	    -prompt-wpm { 
		::options cset -$options(-chk)-wpm $val
	    }
	    -prompt-tone { 
		set cfreq $val
		::options cset -$options(-dto1)-freq $cfreq
		::options cset -$options(-cho)-freq $cfreq
	    }
	    -prompt-gain {
		::options cset -$options(-out)-gain $val
	    }
	    -initial-dits {
		if {$data(word-list) ne {}} { $self prompt-make }
	    }
	    -pool-size {
		if {$data(word-list) ne {}} { $self prompt-make }
	    }
	    -bar-height {
	    }
	    -word-list {
		$self word-load
		$self prompt-make
	    }
	    -dict {
		# trace-puts "update $opt $val"
	    }
	    default { error "uncaught option update $opt" }
	}
	$self save-cwack-config
    }
    #
    #
    #
    method exposed-options {} { 
	return {
	    -chk -cho -dec1 -dec2 -dto1 -dto2 -dti1 -dti2 -out 
	}
    }
    
    method info-option {opt} {
	switch -- $opt {
	    -dict { return {dictionary for decoding morse} }
	    -chk { return {challenge encoder} }
	    -cho { return {challenge oscillator} }
	    -dec1 { return {challenge cw decoder} }
	    -dec2 { return {response cw decoder} }
	    -dto1 { return {challenge tone decoder} }
	    -dto2 { return {response tone decoder} }
	    -dti1 { return {challenge time decoder} }
	    -dti2 { return {response time decoder} }
	    -out { return {output gain} }
	    default { puts "no info-option for $opt" }
	}
    }
    
    method ConfigText {opt val} { $hull configure $opt $val }
    method {Config -dti2} {val} { set options(-dti2) $val }
    method test {} {
	# $self test1
    }
}

# todo 2026-11-19
# parameters:
#	prompt-wpm - prompt keyer words per minute
#	prompt-tone - prompt keyer sidetone frequency
#	prompt-gain - prompt keyer volume
#	init-dits - target prompt start dits
#	pool-size - the number of working prompts in the pool
#	bar-height - the number of correct answers to graduate a prompt from the pool
#	word-file - the word file that supplies the prompts
#	session - the time limit for sessions
# computed:
#	init-index - the index into word-file which is closest to init-dits
#	dits-min - the dits of the first prompt in word-file
#	dits-max - the dits of the last prmmpt in word-file
# loop vars:
#	prompts - dictionary of prompt pool, keyed by word-file index, value is number of correct responses
#	prompt-index - index of prompt chosen
#	prompt-string - [lindex word-file prompt-index]
#	index - current index into word-file for picking new pool entries
# session vars;
#	time - elapsed practice time
#       completed - prompt-index - init-index - pool-size
#	prompt-promotoed - enough correct prompt responses to count as done
#	prompt-right - correct prompt responses
#	prompt-wrong - incorrect prompt responses
#	prompt-pass - unanswered prompts
#	n-total - number of prompts
#	init-index - first and lowest index in session
#	end-index - last and highest index in session
# todo 2026-12-13
# [ ] redo the options panel as a list of options, include both sdrtcl and cwack
# [ ] redo the decoder using the detone components
# [ ] add a stereo to mono component to decode to localize sound
# [ ] only one word-list with filters and random decimation
# [ ] remedial session after main session, redo the repeated uniques at higher bar
#     or maybe just raise the bar on the repeated to give more practise in line
# [ ] simplify the data kept, challenge prompts should be normalized on input
# [ ] allow stretched word space?
# [x] compute digrams and space-grams from the overlearn set
#     digram list composed from digrams in the original set
#     space-grams from initial and terminal letters, and from letters bracketing a space
# [x] build digit and alnum word lists of digrams and spaced digrams
# [ ] add singletons to digit and alnum word lists
# [ ] add the Canadian province, Mexican state, and element abbrevs.
