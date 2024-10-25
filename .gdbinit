target extended-remote :2331
add-symbol-file tfa/build/sc7280/debug/bl31/bl31.elf
add-symbol-file optee_os/out/arm-plat-qcom/core/tee.elf
add-symbol-file u-boot/.output/u-boot

set dprintf-style gdb

define linux
  print "Setting up Linux symbols"
  add-symbol-file linux/.output/vmlinux
end

define log_call
  dprintf $arg0, "$arg0: x0: %#011x, x4: %#011x, x30: %#011x\n", $x0, $x4, $x30
#  b $arg0
#  command
#    silent
#    printf "[GDB] %s: x0: %#011x, x4: %#011x, x30: %#011x\n", (char *)$arg0, $x0, $x4, $x30
#    continue
#  end
end

define breaks
  #b el3_panic
  log_call sync_exception_aarch64
  log_call plat_panic_handler

  # These aren't called
#  log_call irq_aarch64
#  log_call fiq_aarch64
#  log_call serror_aarch64
  b cm_prepare_el3_exit
  command
    silent
    printf "[GDB] TF-A exiting, dropping log level\n"
    set max_log_level=30
    continue
  end
  #b std_svc_smc_handler
  #command
  #  silent
  #  printf "std_svc_smc_handler: 0x%llx x1: 0x%lx x2: 0x%lx x3: 0x%lx x4: 0x%lx\n", smc_fid, x1, x2, x3, x4
  #end
end

define xbt
  set $xbp = (struct stack_frame *)$arg0
  while $xbp && $xbp->prev_ptr > $xbp
    x/2a $xbp->lr
    set $xbp = (void **)$xbp[0]
  end
end

breaks
continue

