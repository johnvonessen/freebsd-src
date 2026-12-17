#-
# SPDX-License-Identifier: BSD-2-Clause
#
# Copyright 2022 Mateusz Piotrowski <0mp@FreeBSD.org>
# Copyright (c) 2025 Klara, Inc.
#
# Redistribution and use in source and binary forms, with or without
# modification, are permitted provided that the following conditions
# are met:
# 1. Redistributions of source code must retain the above copyright
#    notice, this list of conditions and the following disclaimer.
# 2. Redistributions in binary form must reproduce the above copyright
#    notice, this list of conditions and the following disclaimer in the
#    documentation and/or other materials provided with the distribution.
#
# THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
# ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
# IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
# ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
# FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
# DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
# OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
# HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
# LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
# OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
# SUCH DAMAGE.
#

atf_test_case no_cycles
no_cycles_head()
{
	atf_set "descr" "Verify that /etc/rc.d/* contains no cycles"
}

no_cycles_body()
{
	atf_check -s exit:0 -e ignore -o ignore rcorder /etc/rc.d/*
}

atf_test_case oomprotect_all
oomprotect_all_head()
{
	atf_set "descr" "Verify that \${name}_oomprotect=all protects " \
		"the command and all its current and future children"
	atf_set "require.user" "root" # For protect(1).
}

oomprotect_all_body()
{
	if [ "$(sysctl -n security.jail.jailed)" != 0 ]; then
		atf_skip "protect(1) cannot be used in a jail"
	fi

	__name="$(atf_get ident)"
	__pidfile="$(mktemp -t "${__name}.pid")"
	__childpidfile="$(mktemp -t "${__name}.childpid")"
	__script=$(mktemp -t "${__name}.script")

	cat >> "$__script" <<-'LITERAL'
	. /etc/rc.subr
	name="$1"
	pidfile="$2"
	_childpidfile="$3"
	_rc_arg="$4"
	setvar "${name}_oomprotect" all
	command="/usr/sbin/daemon"
	command_args="-P $pidfile -p $_childpidfile -- /bin/sleep 60"
	run_rc_command "$_rc_arg"
	LITERAL

	atf_check -s exit:0 -o inline:"Starting ${__name}.\n" -e empty \
		/bin/sh "$__script" "$__name" "$__pidfile" "$__childpidfile" onestart
	atf_check -s exit:0 -o match:'^..1..... .......1$' -e empty \
		ps -p "$(cat "$__pidfile")" -o flags,flags2
	atf_check -s exit:0 -o match:'^..1..... .......1$' -e empty \
		ps -p "$(cat "$__childpidfile")" -o flags,flags2
	atf_check -s exit:0 -o ignore -e empty \
		/bin/sh "$__script" "$__name" "$__pidfile" "$__childpidfile" onestop
}

atf_test_case oomprotect_yes
oomprotect_yes_head()
{
	atf_set "descr" "Verify that \${name}_oomprotect=yes protects " \
		"the command but not its children"
	atf_set "require.user" "root" # For protect(1).
}

oomprotect_yes_body()
{
	if [ "$(sysctl -n security.jail.jailed)" != 0 ]; then
		atf_skip "protect(1) cannot be used in a jail"
	fi

	__name="$(atf_get ident)"
	__pidfile="$(mktemp -t "${__name}.pid")"
	__script=$(mktemp -t "${__name}.script")

	cat >> "$__script" <<-'LITERAL'
	. /etc/rc.subr
	name="$1"
	pidfile="$2"
	_rc_arg="$3"
	setvar "${name}_oomprotect" yes
	procname="/bin/sleep"
	command="/usr/sbin/daemon"
	command_args="-p $pidfile -- $procname 60"
	run_rc_command "$_rc_arg"
	LITERAL

	atf_check -s exit:0 -o inline:"Starting ${__name}.\n" -e empty \
		/bin/sh "$__script" "$__name" "$__pidfile" onestart
	atf_check -s exit:0 -o match:'^..1..... .......0$' -e empty \
		ps -p "$(cat "$__pidfile")" -ax -o flags,flags2
	atf_check -s exit:0 -o ignore -e empty \
		/bin/sh "$__script" "$__name" "$__pidfile" onestop
}

atf_test_case wait_for_pids_progress
wait_for_pids_progress_head()
{
	atf_set "descr" "Verify that wait_for_pids prints progress updates"
}
wait_for_pids_progress_body()
{
	a=$(sleep 4 >/dev/null & echo $!)
	b=$(sleep 3 >/dev/null & echo $!)
	c=$(sleep 2 >/dev/null & echo $!)
	atf_check \
	    -o inline:"Waiting for PIDS: $a $b $c, $a $b, $a.\n" \
	    /bin/sh -c ". /etc/rc.subr; wait_for_pids $a $b $c"
}

#
# Write an rc.d-style script that records the environment its start
# method runs with.  Arguments: script path, value of rc_clean_env.
#
_clean_env_script()
{
	cat > "$1" <<-LITERAL
	#!/bin/sh
	. /etc/rc.subr
	name=clean_env_test
	_out="\$2"
	_arg3="\$3"
	rc_clean_env="$2"
	start_cmd="clean_env_test_start"
	stop_cmd=":"
	clean_env_test_start()
	{
		/usr/bin/env > "\$_out"
		printf "%s\\n" "\$_arg3" > "\$_out.arg"
	}
	run_rc_command "\$1"
	LITERAL
	chmod +x "$1"
}

atf_test_case clean_env_yes
clean_env_yes_head()
{
	atf_set "descr" "Verify that rc_clean_env=YES gives a directly " \
		"executed rc.d script the same environment as service(8)"
}

clean_env_yes_body()
{
	_clean_env_script "$PWD/script" YES
	atf_check -s exit:0 -o empty -e empty \
		env HOME=/root PATH=/usr/bin:/bin:/usr/local/bin \
		LEAKED_SECRET=hunter2 "$PWD/script" onestart "$PWD/env.out"
	atf_check -s exit:0 -o match:"^HOME=/$" cat env.out
	atf_check -s exit:0 -o match:"^PATH=/sbin:/bin:/usr/sbin:/usr/bin$" \
		cat env.out
	atf_check -s not-exit:0 grep -q "^LEAKED_SECRET=" env.out
	atf_check -s not-exit:0 grep -q "^_rc_env_clean=" env.out
}

atf_test_case clean_env_args
clean_env_args_head()
{
	atf_set "descr" "Verify that rc_clean_env=YES preserves all " \
		"arguments of a directly executed rc.d script"
}

clean_env_args_body()
{
	_clean_env_script "$PWD/script" YES
	atf_check -s exit:0 -o empty -e empty \
		"$PWD/script" onestart "$PWD/env.out" "it's a \$test"
	atf_check -s exit:0 -o inline:"it's a \$test\n" cat env.out.arg
	atf_check -s exit:0 -o match:"^PATH=/sbin:/bin:/usr/sbin:/usr/bin$" \
		cat env.out
}

atf_test_case clean_env_no
clean_env_no_head()
{
	atf_set "descr" "Verify that rc_clean_env=NO preserves the " \
		"environment of a directly executed rc.d script"
}

clean_env_no_body()
{
	_clean_env_script "$PWD/script" NO
	atf_check -s exit:0 -o empty -e empty \
		env LEAKED_SECRET=hunter2 "$PWD/script" onestart "$PWD/env.out"
	atf_check -s exit:0 -o match:"^LEAKED_SECRET=hunter2$" cat env.out
}

atf_test_case clean_env_already_clean
clean_env_already_clean_head()
{
	atf_set "descr" "Verify that rc_clean_env=YES does not re-execute " \
		"a script started by service(8) or rc(8), and that the " \
		"marker is not passed on to the service"
}

clean_env_already_clean_body()
{
	_clean_env_script "$PWD/script" YES
	# service -E variables must survive; a re-exec would drop them.
	atf_check -s exit:0 -o empty -e empty \
		env _rc_env_clean=1 SERVICE_E_VAR=kept \
		"$PWD/script" onestart "$PWD/env.out"
	atf_check -s exit:0 -o match:"^SERVICE_E_VAR=kept$" cat env.out
	atf_check -s not-exit:0 grep -q "^_rc_env_clean=" env.out
}

atf_init_test_cases()
{
	atf_add_test_case clean_env_already_clean
	atf_add_test_case clean_env_args
	atf_add_test_case clean_env_no
	atf_add_test_case clean_env_yes
	atf_add_test_case no_cycles
	atf_add_test_case oomprotect_all
	atf_add_test_case oomprotect_yes
	atf_add_test_case wait_for_pids_progress
}
