<?php
/**
 * Legacy shim — closes the ONBR shell and emits the legacy script bundle
 * (jQuery, Bootstrap, sb-admin, datetimepicker) that non-migrated pages
 * still rely on for dropdowns, modals and the datetime widget.
 */

require_once __DIR__ . '/layout.php';
?>
<!-- Legacy scripts (preserved for non-migrated pages) -->
<script src="https://cdnjs.cloudflare.com/ajax/libs/jquery/3.6.4/jquery.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/bootstrap/4.6.2/js/bootstrap.bundle.min.js"></script>
<script src="https://cdnjs.cloudflare.com/ajax/libs/jquery-easing/1.4.1/jquery.easing.min.js"></script>
<script src="js/sb-admin-2.min.js"></script>
<script src="js/jquery.datetimepicker.js"></script>
<script>
    jQuery(function($){
        if ($.fn.datetimepicker) {
            $('#datetimepicker').datetimepicker({ step: 30, format: 'Y-m-d H:i:s' });
        }
        $('#flash-msg').delay(3000).fadeOut('slow');
    });
</script>
<?php layout_end(); ?>
