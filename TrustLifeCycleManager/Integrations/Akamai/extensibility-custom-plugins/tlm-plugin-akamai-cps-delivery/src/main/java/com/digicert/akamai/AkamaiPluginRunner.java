package com.digicert.akamai;

import java.io.IOException;
import com.digicert.tlm.SdkContext;
import com.digicert.tlm.SdkRuntime;

public class AkamaiPluginRunner {
    public static void main(String[] args) throws IOException {
        new SdkRuntime(AkamaiPluginRunner.class.getPackageName())
                .execute("AkamaiCpsDeliveryPlugin", new SdkContext());
    }
}
