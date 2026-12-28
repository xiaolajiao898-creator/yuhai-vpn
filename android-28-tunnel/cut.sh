
set_() {
  for t in iptables ip6tables; do
    $t -$1 OUTPUT -j DROP; $t -$1 INPUT -j DROP
    $t -$1 OUTPUT -o tun+ -j ACCEPT; $t -$1 INPUT -i tun+ -j ACCEPT
    $t -$1 OUTPUT -o lo -j ACCEPT; $t -$1 INPUT -i lo -j ACCEPT
    $t -$1 OUTPUT -p tcp --sport 5555 -j ACCEPT; $t -$1 INPUT -p tcp --dport 5555 -j ACCEPT
  done
}
trap '' HUP
set_ I; sleep $1; set_ D
