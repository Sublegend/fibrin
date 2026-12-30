#!/bin/sh
echo "--- NB pinholes (from 10.88.2.10 -> 10.88.0.11) ---"
grep "10.88.2.10" /proc/net/nf_conntrack | grep "10.88.0.11" | head -n 5
echo "Total NB pinholes: $(grep '10.88.2.10' /proc/net/nf_conntrack | grep -c '10.88.0.11')"
echo "--- NB replied entries ---"
grep "10.88.2.10" /proc/net/nf_conntrack | grep -v UNREPLIED
echo "--- NB inbound from 10.88.0.11 ---"
grep "src=10.88.0.11" /proc/net/nf_conntrack | head -n 8
