package common;

import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class HelloTest {

    @Test
    void describeMentionsJava() {
        assertTrue(Hello.describe().contains("Java"));
    }

    @Test
    void atLeastOneProcessor() {
        assertTrue(Runtime.getRuntime().availableProcessors() >= 1);
    }
}
