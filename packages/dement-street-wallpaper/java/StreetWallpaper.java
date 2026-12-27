package com.dementstreet.wallpaper;

import android.app.Presentation;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.service.wallpaper.WallpaperService;
import android.util.Log;
import android.view.MotionEvent;
import android.view.SurfaceHolder;
import android.webkit.ConsoleMessage;
import android.webkit.WebChromeClient;
import android.webkit.WebView;

/**
 * Shows assets/street.html as the wallpaper. A wallpaper has a surface but no views, so the WebView is put on a virtual
 * display, and that display draws on the surface.
 */
public class StreetWallpaper extends WallpaperService {
    private static final String TAG = "DementStreet";

    @Override
    public Engine onCreateEngine() {
        return new StreetEngine();
    }

    private class StreetEngine extends Engine {
        private VirtualDisplay display;
        private Presentation window;
        private WebView page;

        @Override
        public void onCreate(SurfaceHolder holder) {
            super.onCreate(holder);
            setTouchEventsEnabled(true);
            setOffsetNotificationsEnabled(true);
        }

        @Override
        public void onSurfaceChanged(SurfaceHolder holder, int format, int width, int height) {
            super.onSurfaceChanged(holder, format, width, height);
            close();
            int dpi = getResources().getDisplayMetrics().densityDpi;
            display = getSystemService(DisplayManager.class)
                .createVirtualDisplay(TAG, width, height, dpi, holder.getSurface(), 0);
            window = new Presentation(StreetWallpaper.this, display.getDisplay(),
                android.R.style.Theme_Material_NoActionBar_Fullscreen);
            page = new WebView(window.getContext());
            page.getSettings().setJavaScriptEnabled(true);
            page.setWebChromeClient(new WebChromeClient() {
                @Override
                public boolean onConsoleMessage(ConsoleMessage message) {
                    Log.i(TAG, message.message());
                    return true;
                }
            });
            page.loadUrl("file:///android_asset/street.html");
            window.setContentView(page);
            window.show();
            onVisibilityChanged(isVisible());
        }

        /** Nothing runs while the wallpaper is not visible, to save the battery. */
        @Override
        public void onVisibilityChanged(boolean visible) {
            if (page == null) return;
            if (visible) {
                page.onResume();
                page.evaluateJavascript("window.street&&street.show(true)", null);
            } else {
                page.evaluateJavascript("window.street&&street.show(false)", null);
                page.onPause();
            }
        }

        /** The view moves along the street with the pages of the home screen, if the launcher reports them. */
        @Override
        public void onOffsetsChanged(float x, float y, float xStep, float yStep, int xPixels, int yPixels) {
            if (page != null && xStep > 0 && xStep < 1) page.evaluateJavascript("window.street&&street.pan(" + x + ")", null);
        }

        @Override
        public void onTouchEvent(MotionEvent event) {
            if (page != null) page.dispatchTouchEvent(event);
        }

        @Override
        public void onSurfaceDestroyed(SurfaceHolder holder) {
            close();
            super.onSurfaceDestroyed(holder);
        }

        private void close() {
            if (page == null) return;
            window.dismiss();
            page.destroy();
            display.release();
            page = null;
            window = null;
            display = null;
        }
    }
}
