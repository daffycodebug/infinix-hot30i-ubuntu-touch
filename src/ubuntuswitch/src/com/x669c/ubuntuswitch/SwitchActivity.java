package com.x669c.ubuntuswitch;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;

/**
 * Asks x669c-switchd (root, Android side) to hand the screen back to Ubuntu by
 * sending "ubuntu" to its loopback port. The Android UI goes away a moment later.
 */
public class SwitchActivity extends Activity {
    private static final int PORT = 47777;
    private Button go;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        int pad = (int) (24 * getResources().getDisplayMetrics().density);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(pad, pad, pad, pad);

        TextView title = new TextView(this);
        title.setText("Ubuntu'ya geç");
        title.setTextSize(22);
        root.addView(title);

        TextView info = new TextView(this);
        info.setText("Android ekranı kapanacak ve Ubuntu açılacak (yeniden başlatmadan).\n\n"
                + "Android'e dönmek için Ubuntu'da \"Android\" uygulamasını kullan.");
        info.setTextSize(16);
        info.setPadding(0, pad / 2, 0, pad);
        root.addView(info);

        go = new Button(this);
        go.setText("Ubuntu'ya geç");
        go.setOnClickListener(v -> {
            go.setEnabled(false);
            go.setText("Ubuntu açılıyor…");
            new Thread(this::requestSwitch).start();
        });
        root.addView(go);

        Button cancel = new Button(this);
        cancel.setText("Vazgeç");
        cancel.setOnClickListener(v -> finish());
        root.addView(cancel);

        root.setGravity(Gravity.CENTER_HORIZONTAL);
        setContentView(root);
    }

    private void requestSwitch() {
        try (Socket s = new Socket()) {
            s.connect(new InetSocketAddress("127.0.0.1", PORT), 2000);
            s.getOutputStream().write("ubuntu\n".getBytes(StandardCharsets.US_ASCII));
        } catch (Exception e) {
            runOnUiThread(() -> {
                go.setText("Geçiş servisine ulaşılamadı");
                go.setEnabled(true);
            });
        }
    }
}
