<?php
echo "
</div>
<!-- End of Main Content -->

</div>
<!-- End of Content Wrapper -->

</div>
<!-- End of Page Wrapper -->

<!-- Scroll to Top Button-->
<a class=\"scroll-to-top rounded\" href=\"#page-top\">
    <i class=\"fas fa-angle-up\"></i>
</a>

<!-- jQuery + Bootstrap via CDN -->
<script src=\"https://cdnjs.cloudflare.com/ajax/libs/jquery/3.6.4/jquery.min.js\"></script>
<script src=\"https://cdnjs.cloudflare.com/ajax/libs/bootstrap/4.6.2/js/bootstrap.bundle.min.js\"></script>
<script src=\"https://cdnjs.cloudflare.com/ajax/libs/jquery-easing/1.4.1/jquery.easing.min.js\"></script>

<!-- Custom scripts -->
<script src=\"js/sb-admin-2.min.js\"></script>
<script src=\"js/jquery.datetimepicker.js\"></script>

<script>
    var today = new Date();
    var date = today.getFullYear() + '-' + (today.getMonth() + 1) + '-' + today.getDate();
    var time = today.getHours() + \":\" + today.getMinutes() + \":\" + today.getSeconds();
    var dateTime = date + ' ' + time;

    \$('#datetimepicker').datetimepicker({
        step: 30,
        format: 'Y-m-d H:i:s',
    });

    \$(document).ready(function() {
        \$(\"#flash-msg\").delay(3000).fadeOut(\"slow\");
    });
</script>
";
?>
