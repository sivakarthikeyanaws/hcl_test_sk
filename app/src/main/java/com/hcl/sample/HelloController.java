package com.hcl.sample;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class HelloController {

    private final String cloud;
    private final String version;

    public HelloController(@Value("${app.cloud:local}") String cloud,
                           @Value("${app.version:dev}") String version) {
        this.cloud = cloud;
        this.version = version;
    }

    @GetMapping("/")
    public Map<String, Object> hello() {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("message", "Hello from sample-app");
        body.put("cloud", cloud);
        body.put("version", version);
        body.put("pod", hostname());
        body.put("time", Instant.now().toString());
        return body;
    }

    private static String hostname() {
        try {
            return InetAddress.getLocalHost().getHostName();
        } catch (UnknownHostException e) {
            return "unknown";
        }
    }
}
