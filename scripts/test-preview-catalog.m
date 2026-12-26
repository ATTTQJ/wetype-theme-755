#import "../Sources/WTPreviewCatalogStore.h"
#import <sys/file.h>
#import <fcntl.h>
#import <unistd.h>

static void require(BOOL pass, const char *message) {
    if (!pass) { fprintf(stderr, "%s\n", message); exit(1); }
}

int main(void) {
    @autoreleasepool {
        NSURL *directory = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        require([fm createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:NULL], "fixture directory");
        NSURL *url = [directory URLByAppendingPathComponent:@"catalog.plist"];
        require([@{@"older":@{@"existing":@YES}} writeToURL:url atomically:YES], "seed previous-version entry");
        __block unsigned calls = 0;
        dispatch_semaphore_t started = dispatch_semaphore_create(0), resume = dispatch_semaphore_create(0);
        WTPreviewCatalogStore *store = [[WTPreviewCatalogStore alloc] initWithURLProvider:^NSURL *{
            require(!NSThread.isMainThread, "storage accessed on layout thread");
            if (++calls == 1) {
                dispatch_semaphore_signal(started);
                require(dispatch_semaphore_wait(resume, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0, "publisher blocked on writer");
            }
            return url;
        }];
        NSString *panel = @"main";
        [store publish:@{@"version":@0} forPanel:panel];
        require(dispatch_semaphore_wait(started, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0, "writer not started");
        for (unsigned i = 1; i <= 200; i++)
            [store publish:@{@"version":@(i)} forPanel:panel];
        [store publish:@{@"case":@"upper"} forPanel:@"second"];
        dispatch_semaphore_signal(resume);
        require([store flushOnHide], "flush latest before keyboard suspension");
        NSDictionary *file = [NSDictionary dictionaryWithContentsOfURL:url];
        require([file[panel][@"version"] isEqual:@200] && [file[@"second"][@"case"] isEqual:@"upper"] &&
                [file[@"older"][@"existing"] isEqual:@YES], "coalesced writes must not lose panels or latest value");
        require(calls == 2, "bounded single in-flight plus newest coalesced batch");
        // Simulate another extension holding the catalog lock. This must not
        // deadlock the hide barrier or let an older failed batch win.
        int fd = open([url URLByAppendingPathExtension:@"lock"].fileSystemRepresentation, O_RDWR);
        require(fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0, "acquire contended lock");
        [store publish:@{@"version":@201} forPanel:panel];
        require(![store flushOnHide], "report contention without blocking");
        [store publish:@{@"version":@202} forPanel:panel];
        require(![store flushOnHide], "retain newer dirty snapshot");
        require([[[NSDictionary dictionaryWithContentsOfURL:url] objectForKey:panel][@"version"] isEqual:@200], "old catalog intact");
        close(fd);
        require([store flushOnHide], "retry on release");
        require([[[NSDictionary dictionaryWithContentsOfURL:url] objectForKey:panel][@"version"] isEqual:@202], "newest wins after retry");
        WTPreviewCatalogStore *other = [[WTPreviewCatalogStore alloc] initWithURLProvider:^NSURL *{ return url; }];
        [other publish:@{@"flag":@1} forPanel:@"another-process"];
        require([other flushOnHide], "second writer");
        [store publish:@{@"version":@203} forPanel:panel];
        require([store flushOnHide], "fresh merge after second writer");
        require([[[NSDictionary dictionaryWithContentsOfURL:url] objectForKey:@"another-process"][@"flag"] isEqual:@1], "writer must preserve external panel changes");
        for (int i=0; i<75; i++) {
            NSString *key = [NSString stringWithFormat:@"panel.%d", i];
            [store publish:@{@"id":@(i)} forPanel:key];
        }
        require([store flushOnHide] && [[NSDictionary dictionaryWithContentsOfURL:url] count] == 48, "bounded catalog");
        [fm removeItemAtURL:directory error:NULL];
        puts("preview catalog: coalescing, lifecycle flush, contention, last-write-wins, bounded storage passed");
    }
    return 0;
}
