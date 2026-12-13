#!/bin/sh
sleep 60
omcicli mib set 84 0x1102 FwdOp 0x00
omcicli mib set 84 0x110b FwdOp 0x00
