package com.pandora.log.controller;

import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.pandora.log.common.ApiResponse;
import com.pandora.log.common.PageResult;
import com.pandora.log.service.CrmWorkflowService;
import com.pandora.log.service.CrmWorkflowService.OfflineOrderDto;
import com.pandora.log.service.CrmWorkflowService.ReviewInput;
import com.pandora.log.service.CrmWorkflowService.ReviewView;
import com.pandora.log.service.CrmWorkflowService.ServiceRequestDto;

@RestController
@RequestMapping("/api/crm")
public class CrmReviewController {
    private final CrmWorkflowService service;
    public CrmReviewController(CrmWorkflowService service) { this.service = service; }

    @GetMapping("/offline-orders")
    public ApiResponse<PageResult<ReviewView>> orders(@RequestParam(required = false) String status,
            @RequestParam(required = false) String keyword, @RequestParam(required = false) Integer page,
            @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.reviewList(true, status, null, keyword, page, size));
    }

    @GetMapping("/offline-orders/{id}")
    public ApiResponse<ReviewView> order(@PathVariable Long id) {
        return ApiResponse.success(service.reviewDetail(true, id));
    }

    @GetMapping("/service-requests")
    public ApiResponse<PageResult<ReviewView>> requests(@RequestParam(required = false) String status,
            @RequestParam(required = false) String type, @RequestParam(required = false) String keyword,
            @RequestParam(required = false) Integer page, @RequestParam(required = false) Integer size) {
        return ApiResponse.success(service.reviewList(false, status, type, keyword, page, size));
    }

    @GetMapping("/service-requests/{id}")
    public ApiResponse<ReviewView> request(@PathVariable Long id) {
        return ApiResponse.success(service.reviewDetail(false, id));
    }

    @PostMapping("/offline-orders/{id}/review")
    public ApiResponse<OfflineOrderDto> reviewOrder(@PathVariable Long id, @RequestBody ReviewInput input) {
        return ApiResponse.success(service.reviewOrder(id, input));
    }

    @PostMapping("/service-requests/{id}/review")
    public ApiResponse<ServiceRequestDto> reviewRequest(@PathVariable Long id, @RequestBody ReviewInput input) {
        return ApiResponse.success(service.reviewRequest(id, input));
    }
}
